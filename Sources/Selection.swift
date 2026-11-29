import AppKit

/// Full-screen dimmed overlays (one per display) where the user drags out an
/// area. Esc, right-click, or a plain click cancels.
@MainActor
final class SelectionController {
    private var windows: [NSWindow] = []
    private var finished = false
    private let completion: (CaptureRequest?) -> Void

    init(completion: @escaping (CaptureRequest?) -> Void) {
        self.completion = completion
    }

    func begin() {
        // Closing the last editor hides the app; a hidden app's windows stay invisible.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        windows = NSScreen.screens.compactMap(makeOverlay)
        NSApp.activate(ignoringOtherApps: true)
        let mouse = NSEvent.mouseLocation
        let keyWindow = windows.first { $0.frame.contains(mouse) } ?? windows.first
        keyWindow?.makeKeyAndOrderFront(nil)
        keyWindow?.makeFirstResponder(keyWindow?.contentView)
        NSCursor.crosshair.push()
    }

    func cancel() { end(nil) }

    private func makeOverlay(for screen: NSScreen) -> NSWindow? {
        guard let displayID = screen.displayID else { return nil }
        let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .screenSaver
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.onCancel = { [weak self] in self?.cancel() }
        view.onFinish = { [weak self] local in
            let global = local.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
                .integral.intersection(screen.frame)
            self?.end(CaptureRequest(rect: global, screenFrame: screen.frame,
                                     visibleFrame: screen.visibleFrame, displayID: displayID))
        }
        window.contentView = view
        window.setFrame(screen.frame, display: false)
        window.orderFrontRegardless()
        return window
    }

    private func end(_ request: CaptureRequest?) {
        guard !finished else { return }
        finished = true
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }
        windows = []
        completion(request)
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class SelectionView: NSView {
    var onFinish: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    private var anchor: CGPoint?
    private var selection: CGRect?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with event: NSEvent) {
        anchor = point(of: event)
        selection = nil
    }

    override func mouseDragged(with event: NSEvent) {
        guard let anchor else { return }
        selection = Geometry.rect(from: anchor, to: point(of: event))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { anchor = nil }
        guard let selection, selection.width >= Config.minSelectionSize,
              selection.height >= Config.minSelectionSize else {
            onCancel?()
            return
        }
        onFinish?(selection)
    }

    override func rightMouseDown(with event: NSEvent) { onCancel?() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }   // Esc
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.set()
        bounds.fill(using: .copy)
        let dim = NSBezierPath(rect: bounds)
        if let selection {
            dim.append(NSBezierPath(rect: selection))
            dim.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.3).setFill()
        dim.fill()

        guard let selection else { return }
        NSColor.white.setStroke()
        let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
        border.lineWidth = 1
        border.stroke()
        drawSizeLabel(for: selection)
    }

    private func drawSizeLabel(for rect: CGRect) {
        let text = "\(Int(rect.width)) × \(Int(rect.height))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attrs)
        let pill = CGRect(x: rect.maxX - size.width - 10, y: max(rect.minY - size.height - 10, 2),
                          width: size.width + 10, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 4, yRadius: 4).fill()
        text.draw(at: CGPoint(x: pill.minX + 5, y: pill.minY + 2), withAttributes: attrs)
    }

    private func point(of event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, bounds.minX), bounds.maxX), y: min(max(p.y, bounds.minY), bounds.maxY))
    }
}
