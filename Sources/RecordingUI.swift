import AppKit

/// Runs one recording: a red frame around the area, a floating Stop button
/// with the elapsed time, and the ScreenRecorder underneath. Both windows
/// sit outside the recorded area and are excluded from capture anyway.
@MainActor
final class RecordingController {
    private let request: CaptureRequest
    private let frameWindow: NSWindow
    private let panel: NSPanel
    private let stopButton: NSButton
    private var recorder: ScreenRecorder?
    private var timer: Timer?
    private var startedAt = Date()
    private var stopRequested = false
    private var reported = false
    private let onFinish: (Result<Recording, Error>) -> Void

    init(request: CaptureRequest, onFinish: @escaping (Result<Recording, Error>) -> Void) {
        self.request = request
        self.onFinish = onFinish
        frameWindow = Self.makeFrameWindow(around: request.rect)
        stopButton = NSButton(title: "Stop  0:00", target: nil, action: nil)
        panel = Self.makePanel(containing: stopButton)
        stopButton.target = self
        stopButton.action = #selector(stopClicked(_:))
        position(panel, near: request)
    }

    func start() {
        frameWindow.orderFrontRegardless()
        panel.orderFrontRegardless()
        Task {
            do {
                // Let the window server list the frame and Stop panel, so the
                // capture filter can exclude them.
                try await Task.sleep(for: Config.postHideDelay)
                let recorder = try await ScreenRecorder.start(request) { [weak self] _ in
                    Task { @MainActor in self?.stop() }          // keep whatever was recorded
                }
                self.recorder = recorder
                if stopRequested {
                    await finish()
                } else {
                    startedAt = Date()
                    startTimer()
                }
            } catch {
                tearDownUI()
                report(.failure(stopRequested ? CancellationError() : error))
            }
        }
    }

    func stop() {
        guard !stopRequested else { return }
        stopRequested = true
        tearDownUI()
        if recorder != nil { Task { await finish() } }   // else start() finishes once the stream is up
    }

    @objc private func stopClicked(_ sender: Any?) { stop() }

    private func finish() async {
        guard let recorder else { return }
        self.recorder = nil
        do {
            report(.success(try await recorder.stop()))
        } catch {
            report(.failure(error))
        }
    }

    private func report(_ result: Result<Recording, Error>) {
        guard !reported else { return }
        reported = true
        onFinish(result)
    }

    private func startTimer() {
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let elapsed = Date().timeIntervalSince(startedAt)
        let seconds = Int(elapsed)
        stopButton.title = String(format: "Stop  %d:%02d", seconds / 60, seconds % 60)
        if elapsed >= Config.maxRecordingSeconds { stop() }
    }

    private func tearDownUI() {
        timer?.invalidate()
        timer = nil
        frameWindow.orderOut(nil)
        panel.orderOut(nil)
    }

    // MARK: - Windows

    private static func makeFrameWindow(around rect: CGRect) -> NSWindow {
        let frame = rect.insetBy(dx: -RecordingFrameView.outset, dy: -RecordingFrameView.outset)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.contentView = RecordingFrameView(frame: CGRect(origin: .zero, size: frame.size))
        return window
    }

    private static func makePanel(containing button: NSButton) -> NSPanel {
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.image = NSImage(systemSymbolName: "stop.fill", accessibilityDescription: "Stop")
        button.imagePosition = .imageLeading
        button.contentTintColor = .systemRed
        button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        button.toolTip = "Stop recording (or press the recording shortcut again, or click KMshot in the Dock)"
        button.title = "Stop  00:00"                        // widest title, for sizing
        button.sizeToFit()
        button.title = "Stop  0:00"

        let padding: CGFloat = 6
        let size = CGSize(width: button.frame.width + 2 * padding, height: button.frame.height + 2 * padding)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let background = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 10
        button.setFrameOrigin(CGPoint(x: padding, y: padding))
        background.addSubview(button)
        panel.contentView = background
        return panel
    }

    /// Below the area if there's room, else above, else inside its bottom edge.
    private func position(_ panel: NSPanel, near request: CaptureRequest) {
        let size = panel.frame.size
        let area = request.rect.insetBy(dx: -RecordingFrameView.outset, dy: -RecordingFrameView.outset)
        let screen = request.visibleFrame
        let x = min(max(area.midX - size.width / 2, screen.minX + 4), screen.maxX - size.width - 4)
        let below = area.minY - Config.stopPanelGap - size.height
        let above = area.maxY + Config.stopPanelGap
        let y: CGFloat
        if below >= screen.minY {
            y = below
        } else if above + size.height <= screen.maxY {
            y = above
        } else {
            y = request.rect.minY + Config.stopPanelGap
        }
        panel.setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
    }
}

private final class RecordingFrameView: NSView {
    static let outset: CGFloat = 4

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.set()
        bounds.fill(using: .copy)
        let border = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        border.lineWidth = 2.5
        Config.annotationColor.setStroke()
        border.stroke()
    }
}
