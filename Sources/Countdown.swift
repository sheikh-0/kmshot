import AppKit

/// Click-through dashed frame + countdown badge around the selection. The
/// frame is hidden (and excluded from capture) before pixels are grabbed.
@MainActor
final class CountdownController {
    private let window: NSWindow
    private let view: CountdownView
    private var remaining: Int
    private var timer: Timer?
    private var done = false
    private let onFire: @MainActor () -> Void

    init(request: CaptureRequest, seconds: Int, onFire: @escaping @MainActor () -> Void) {
        self.remaining = seconds
        self.onFire = onFire
        let frame = request.rect.insetBy(dx: -Config.frameOutset, dy: -Config.frameOutset)
        window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        view = CountdownView(frame: CGRect(origin: .zero, size: frame.size), remaining: seconds)
        window.contentView = view
    }

    func start() {
        window.setFrame(window.frame, display: true)
        window.orderFrontRegardless()
        guard remaining > 0 else { fireNow(); return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Skip the rest of the countdown (hotkey pressed again).
    func fireNow() {
        guard stop() else { return }
        let onFire = self.onFire
        Task { @MainActor in
            try? await Task.sleep(for: Config.postHideDelay)
            onFire()
        }
    }

    func cancel() { _ = stop() }

    private func tick() {
        remaining -= 1
        view.remaining = remaining
        if remaining <= 0 { fireNow() }
    }

    /// Returns false if already stopped.
    private func stop() -> Bool {
        guard !done else { return false }
        done = true
        timer?.invalidate()
        timer = nil
        window.orderOut(nil)
        return true
    }
}

private final class CountdownView: NSView {
    var remaining: Int { didSet { needsDisplay = true } }

    init(frame: CGRect, remaining: Int) {
        self.remaining = remaining
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.set()
        bounds.fill(using: .copy)
        let selection = bounds.insetBy(dx: Config.frameOutset, dy: Config.frameOutset)

        let frame = NSBezierPath(rect: selection.insetBy(dx: -2, dy: -2))
        frame.lineWidth = 2
        frame.setLineDash([7, 4], count: 2, phase: 0)
        Config.annotationColor.setStroke()
        frame.stroke()

        let d = Config.badgeDiameter
        let badge = CGRect(x: selection.maxX - d / 2, y: selection.maxY - d / 2, width: d, height: d)
        Config.annotationColor.setFill()
        NSBezierPath(ovalIn: badge).fill()
        let text = "\(max(remaining, 0))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2), withAttributes: attrs)
    }
}
