import AppKit
import ScreenCaptureKit

/// What the user selected: a rect in AppKit global coordinates on one display.
struct CaptureRequest {
    let rect: CGRect
    let screenFrame: CGRect
    let visibleFrame: CGRect
    let displayID: CGDirectDisplayID
}

enum CaptureError: LocalizedError {
    case displayNotFound
    case emptyRect

    var errorDescription: String? {
        switch self {
        case .displayNotFound: return "The display for this selection is no longer available."
        case .emptyRect: return "The selected area is empty."
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}

enum ScreenCapturer {
    /// Captures the requested area at native (Retina) resolution, leaving out
    /// KMshot's own windows.
    static func capture(_ request: CaptureRequest) async throws -> CGImage {
        let local = Geometry.displayLocalTopLeft(request.rect, screenFrame: request.screenFrame)
        guard local.width >= 1, local.height >= 1 else { throw CaptureError.emptyRect }

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == request.displayID }) else {
            throw CaptureError.displayNotFound
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)

        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.sourceRect = local
        config.width = Int((local.width * scale).rounded())
        config.height = Int((local.height * scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
