import AppKit
import Carbon.HIToolbox

/// All tunables in one place. User-changeable values live in Settings and
/// take their defaults from here.
enum Config {
    // Capture
    static let defaultCaptureDelay = 5
    static let maxCaptureDelay = 30
    static let defaultScreenshotShortcut = Shortcut(keyCode: UInt32(kVK_ANSI_2),
                                                    modifiers: UInt32(cmdKey | shiftKey), key: "2")
    /// ⇧⌘3/4/5 belong to macOS's own screenshot tools, so recording defaults to ⇧⌘1.
    static let defaultRecordingShortcut = Shortcut(keyCode: UInt32(kVK_ANSI_1),
                                                   modifiers: UInt32(cmdKey | shiftKey), key: "1")
    static let minSelectionSize: CGFloat = 4
    /// Launch argument that suppresses the capture-on-open (login items are detected automatically).
    static let quietLaunchFlag = "--background"
    /// Pause between hiding the countdown frame and grabbing pixels.
    static let postHideDelay: Duration = .milliseconds(120)

    // Recording
    static let defaultVideoFormat = VideoFormat.gif
    /// ~/Movies isn't privacy-protected (unlike Desktop/Documents), so saving there never prompts.
    static let defaultSaveFolder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Movies/KMshot", isDirectory: true)
    static let recordingFPS: Int32 = 30
    static let maxRecordingSeconds: TimeInterval = 600
    static let maxVideoDimension: CGFloat = 3840      // pixels, longest side
    static let videoBitsPerPixel = 0.12                // bitrate = width * height * fps * this
    static let keyFrameInterval = 30                   // frames; a short GOP keeps scrubbing precise
    static let gifFPS = 12.0
    static let gifMaxDimension: CGFloat = 1600         // pixels, longest side; GIFs are saved at 1x
    static let minAnnotationSpan = 0.1                 // seconds

    // Annotations (sizes in image points)
    static let annotationColor = NSColor(srgbRed: 0.95, green: 0.12, blue: 0.10, alpha: 1)
    static let outlineColor = NSColor.white
    static let outlineWidth: CGFloat = 1.5
    static let penWidth: CGFloat = 5
    static let arrowShaftWidth: CGFloat = 11
    static let arrowHeadLength: CGFloat = 34
    static let arrowHeadWidth: CGFloat = 36
    static let minArrowLength: CGFloat = 6
    static let fontSize: CGFloat = 28
    static let textOutlineWidth: CGFloat = 12    // % of font size, stroke-only pass

    // Editor windows
    static let toolbarHeight: CGFloat = 44
    static let minEditorWidth: CGFloat = 480
    static let minVideoEditorWidth: CGFloat = 720
    static let editorMargin: CGFloat = 40
    static let titleBarAllowance: CGFloat = 32
    static let timelineInset: CGFloat = 12
    static let filmstripHeight: CGFloat = 44
    static let laneAreaHeight: CGFloat = 34
    static let timelineGap: CGFloat = 6
    static var timelineHeight: CGFloat { filmstripHeight + laneAreaHeight + 3 * timelineGap }

    // Countdown / recording frame
    static let frameOutset: CGFloat = 16
    static let badgeDiameter: CGFloat = 30
    static let stopPanelGap: CGFloat = 10
}
