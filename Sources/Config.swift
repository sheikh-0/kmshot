import AppKit
import Carbon.HIToolbox

/// All tunables in one place.
enum Config {
    // Capture
    static let captureDelaySeconds = 5
    static let hotKeyCode = UInt32(kVK_ANSI_2)                 // Cmd+Shift+2
    static let hotKeyModifiers = UInt32(cmdKey | shiftKey)
    static let hotKeyDisplay = "⌘⇧2"
    static let minSelectionSize: CGFloat = 4
    /// Launch argument that suppresses the capture-on-open (login items are detected automatically).
    static let quietLaunchFlag = "--background"
    /// Pause between hiding the countdown frame and grabbing pixels.
    static let postHideDelay: Duration = .milliseconds(120)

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

    // Editor window
    static let toolbarHeight: CGFloat = 44
    static let minEditorWidth: CGFloat = 480
    static let editorMargin: CGFloat = 40
    static let titleBarAllowance: CGFloat = 32

    // Countdown frame
    static let frameOutset: CGFloat = 16
    static let badgeDiameter: CGFloat = 30
}
