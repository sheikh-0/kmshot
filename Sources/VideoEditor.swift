import AppKit
import AVFoundation

/// Annotation window for a recording: player + canvas overlay, toolbar and
/// timeline. Closing it saves the annotated recording in the chosen format
/// and copies the file; Discard throws it away.
@MainActor
final class VideoEditorController: NSObject, NSWindowDelegate, CaptureEditor {
    private enum State { case editing, saving, done }

    private let recording: Recording
    private let duration: Double
    private let createdAt = Date()
    private let player: AVPlayer
    private let window: EditorWindow
    private let canvas: CanvasView
    private let playerView: PlayerView
    private let timeline: TimelineView
    private let toolPicker: NSSegmentedControl
    private let playButton = NSButton()
    private let timeLabel = NSTextField(labelWithString: "")
    private let progressOverlay = ProgressOverlay()
    private var timeObserver: Any?
    private var state = State.editing
    private var discarding = false
    private var pendingError: Error?
    /// Background save failed; the app shows the editor again once it's idle.
    var onNeedsAttention: (() -> Void)?
    var needsAttention: Bool { pendingError != nil }
    private let onClose: (VideoEditorController) -> Void

    init(recording: Recording, duration: Double, visibleFrame: CGRect,
         onClose: @escaping (VideoEditorController) -> Void) {
        self.recording = recording
        self.duration = duration
        self.onClose = onClose
        player = AVPlayer(url: recording.url)
        player.actionAtItemEnd = .pause

        let room = CGSize(width: visibleFrame.width - 2 * Config.editorMargin,
                          height: visibleFrame.height - 2 * Config.editorMargin - Config.toolbarHeight
                              - Config.timelineHeight - Config.titleBarAllowance)
        let zoom = Geometry.fitZoom(content: recording.pointSize, into: room)
        canvas = CanvasView(image: nil, pointSize: recording.pointSize, zoom: zoom)
        canvas.newItemEnd = duration
        playerView = PlayerView(player: player, frame: canvas.frame)
        toolPicker = NSSegmentedControl(labels: Tool.allCases.map(\.label), trackingMode: .selectOne,
                                        target: nil, action: nil)

        let contentSize = CGSize(width: max(canvas.frame.width, Config.minVideoEditorWidth),
                                 height: canvas.frame.height + Config.toolbarHeight + Config.timelineHeight)
        timeline = TimelineView(frame: CGRect(x: 0, y: 0, width: contentSize.width, height: Config.timelineHeight),
                                duration: duration)
        window = EditorWindow(contentRect: CGRect(origin: .zero, size: contentSize),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()

        window.title = "KMshot — close to save \(Settings.videoFormat.shortLabel) & copy"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.keyHandler = { [weak self] event in self?.handleKeyEquivalent(event) ?? false }
        layout(contentSize: contentSize)
        center(in: visibleFrame)
        wireUp()
        timeline.loadThumbnails(asset: player.currentItem?.asset ?? AVURLAsset(url: recording.url),
                                aspect: recording.pointSize.width / max(recording.pointSize.height, 1))
        timeChanged(0)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        if let pendingError {
            self.pendingError = nil
            showSaveError(pendingError)
        }
    }

    func finishForNewCapture() {
        window.orderOut(nil)
        if state == .editing { save(inBackground: true) }
    }

    // MARK: - Wiring

    private func wireUp() {
        canvas.onToolShortcut = { [weak self] tool in self?.select(tool) }
        canvas.onCloseRequest = { [weak self] in self?.window.performClose(nil) }
        canvas.onInteraction = { [weak self] in self?.player.pause() }
        canvas.onItemsChanged = { [weak self] in self?.itemsChanged() }
        canvas.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        timeline.onSeek = { [weak self] time in self?.seek(to: time) }
        timeline.onSelect = { [weak self] index in self?.canvas.selectedIndex = index }
        timeline.onSpanChange = { [weak self] index, start, end in self?.canvas.setSpan(at: index, start: start, end: end) }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) {
            [weak self] time in
            MainActor.assumeIsolated { self?.timeChanged(time.seconds) }
        }
    }

    private func itemsChanged() {
        timeline.spans = canvas.items.map { ($0.start, $0.end) }
        timeline.selected = canvas.selectedIndex
    }

    private func timeChanged(_ time: Double) {
        let time = min(max(time.isFinite ? time : 0, 0), duration)
        canvas.currentTime = time
        timeline.playhead = time
        timeLabel.stringValue = "\(Self.format(time)) / \(Self.format(duration))"
        let playing = player.rate != 0
        playButton.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill",
                                   accessibilityDescription: playing ? "Pause" : "Play")
    }

    private static func format(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded(.down))
        return String(format: "%d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }

    // MARK: - Playback

    @objc private func togglePlay(_ sender: Any?) {
        canvas.commitText()
        if player.rate != 0 {
            player.pause()
        } else {
            if canvas.currentTime >= duration - 0.05 { seek(to: 0) }
            player.play()
        }
        timeChanged(player.currentTime().seconds)
        window.makeFirstResponder(canvas)
    }

    private func seek(to time: Double) {
        player.pause()
        player.seek(to: CMTime(seconds: time, preferredTimescale: 6000), toleranceBefore: .zero, toleranceAfter: .zero)
        timeChanged(time)
    }

    private func step(_ frames: Int) {
        player.pause()
        player.currentItem?.step(byCount: frames)
    }

    // MARK: - Keys

    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch Int(event.keyCode) {
        case 49: togglePlay(nil)                                         // Space
        case 123: step(-1)                                               // ←
        case 124: step(1)                                                // →
        case 51, 117:                                                    // ⌫, ⌦
            guard let index = canvas.selectedIndex else { NSSound.beep(); return true }
            canvas.removeItem(at: index)
        default: return false
        }
        return true
    }

    private func handleKeyEquivalent(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "z": canvas.undo(); return true
        case "w": window.performClose(nil); return true
        case "\u{8}", "\u{7f}":                                                          // ⌘⌫
            guard !canvas.isEditingText else { return false }
            discard(nil)
            return true
        default: return false
        }
    }

    // MARK: - Actions

    @objc private func toolChanged(_ sender: NSSegmentedControl) {
        canvas.tool = Tool(rawValue: sender.selectedSegment) ?? .arrow
        window.makeFirstResponder(canvas)
    }

    @objc private func undo(_ sender: Any?) {
        canvas.undo()
        window.makeFirstResponder(canvas)
    }

    @objc private func saveAndClose(_ sender: Any?) { window.performClose(nil) }

    @objc private func discard(_ sender: Any?) {
        guard state == .editing else { return }
        discarding = true
        window.close()
    }

    private func select(_ tool: Tool) {
        toolPicker.selectedSegment = tool.rawValue
        canvas.tool = tool
    }

    // MARK: - Closing / saving

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        switch state {
        case .editing:
            if discarding { return true }
            save(inBackground: false)
            return false
        case .saving: return false
        case .done: return true
        }
    }

    func windowWillClose(_ notification: Notification) {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.pause()
        if discarding { try? FileManager.default.removeItem(at: recording.url) }
        window.delegate = nil
        onClose(self)
    }

    /// Exports, saves to the recordings folder and copies the file. The copy
    /// is skipped if something else was copied meanwhile (e.g. a newer capture).
    private func save(inBackground: Bool) {
        state = .saving
        canvas.commitText()
        player.pause()
        let format = Settings.videoFormat
        let folder = Settings.saveFolder
        let items = canvas.items
        let changeCount = NSPasteboard.general.changeCount
        if !inBackground { progressOverlay.show(in: window.contentView, title: "Saving \(format.shortLabel)…") }

        Task {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let destination = RecordingFiles.uniqueURL(in: folder, baseName: RecordingFiles.baseName(for: createdAt),
                                                           fileExtension: format.fileExtension)
                let overlay = progressOverlay
                try await VideoExporter.export(source: recording.url, to: destination, format: format,
                                               pointSize: recording.pointSize, items: items) { fraction in
                    Task { @MainActor in overlay.progress = fraction }
                }
                if NSPasteboard.general.changeCount == changeCount {
                    Clipboard.copyFile(destination)
                } else {
                    NSLog("KMshot: clipboard changed during export; saved \(destination.path) without copying")
                }
                try? FileManager.default.removeItem(at: recording.url)
                state = .done
                window.close()
            } catch {
                NSLog("KMshot: saving recording failed: \(error)")
                state = .editing
                progressOverlay.hide()
                if inBackground {
                    pendingError = error         // don't pop up over a capture in progress
                    onNeedsAttention?()
                } else {
                    showSaveError(error)
                }
            }
        }
    }

    private func showSaveError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Couldn't save the recording"
        alert.informativeText = "\(error.localizedDescription)\n\nCheck the save folder in KMshot Settings, then close the window to try again."
        alert.beginSheetModal(for: window)
    }

    // MARK: - Layout

    private func layout(contentSize: CGSize) {
        guard let content = window.contentView else { return }
        content.wantsLayer = true
        content.addSubview(timeline)

        let videoOrigin = CGPoint(x: ((contentSize.width - canvas.frame.width) / 2).rounded(), y: Config.timelineHeight)
        let backdrop = NSView(frame: CGRect(x: 0, y: Config.timelineHeight, width: contentSize.width,
                                            height: canvas.frame.height))
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor.black.cgColor
        content.addSubview(backdrop)
        playerView.setFrameOrigin(videoOrigin)
        canvas.setFrameOrigin(videoOrigin)
        content.addSubview(playerView)
        content.addSubview(canvas)                                   // above the player

        let toolbar = NSView(frame: CGRect(x: 0, y: Config.timelineHeight + canvas.frame.height,
                                           width: contentSize.width, height: Config.toolbarHeight))
        content.addSubview(toolbar)
        buildToolbar(toolbar, width: contentSize.width)
    }

    private func buildToolbar(_ toolbar: NSView, width: CGFloat) {
        for tool in Tool.allCases {
            toolPicker.setImage(NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.label),
                                forSegment: tool.rawValue)
            toolPicker.setToolTip("\(tool.label) (\(tool.shortcut.uppercased()))", forSegment: tool.rawValue)
        }
        toolPicker.selectedSegment = Tool.arrow.rawValue
        toolPicker.target = self
        toolPicker.action = #selector(toolChanged(_:))

        let undoButton = NSButton(title: "Undo", target: self, action: #selector(undo(_:)))
        undoButton.toolTip = "Undo last annotation (⌘Z)"
        playButton.bezelStyle = .rounded
        playButton.target = self
        playButton.action = #selector(togglePlay(_:))
        playButton.toolTip = "Play / pause (Space). ← → step one frame"
        playButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        timeLabel.textColor = .secondaryLabelColor
        timeLabel.stringValue = "\(Self.format(duration)) / \(Self.format(duration))"

        let format = Settings.videoFormat.shortLabel
        let saveButton = NSButton(title: "Save \(format) & Copy", target: self, action: #selector(saveAndClose(_:)))
        saveButton.keyEquivalent = ""
        saveButton.toolTip = "Save to \(Settings.saveFolder.path), copy the file and close (Esc / Return / ⌘W)"
        let discardButton = NSButton(title: "Discard", target: self, action: #selector(discard(_:)))
        discardButton.toolTip = "Close without saving (⌘⌫)"

        var x: CGFloat = 12
        for control in [toolPicker, undoButton, playButton, timeLabel] as [NSControl] {
            control.sizeToFit()
            control.setFrameOrigin(CGPoint(x: x, y: ((Config.toolbarHeight - control.frame.height) / 2).rounded()))
            toolbar.addSubview(control)
            x = control.frame.maxX + 8
        }
        var right = width - 12
        for control in [saveButton, discardButton] {
            control.sizeToFit()
            right -= control.frame.width
            control.setFrameOrigin(CGPoint(x: right, y: ((Config.toolbarHeight - control.frame.height) / 2).rounded()))
            toolbar.addSubview(control)
            right -= 8
        }
    }

    private func center(in visibleFrame: CGRect) {
        let size = window.frame.size
        window.setFrameOrigin(CGPoint(x: visibleFrame.midX - size.width / 2,
                                      y: visibleFrame.midY - size.height / 2))
    }
}

/// Hosts an AVPlayerLayer sized to the view.
final class PlayerView: NSView {
    private let playerLayer: AVPlayerLayer

    init(player: AVPlayer, frame: CGRect) {
        playerLayer = AVPlayerLayer(player: player)
        super.init(frame: frame)
        wantsLayer = true
        playerLayer.videoGravity = .resize
        playerLayer.frame = bounds
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }
}

/// Dimmed cover with a progress bar; swallows clicks while saving.
final class ProgressOverlay: NSView {
    private let bar = NSProgressIndicator()
    private let label = NSTextField(labelWithString: "")

    var progress: Double = 0 { didSet { bar.doubleValue = min(max(progress, 0), 1) } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        bar.style = .bar
        label.textColor = .white
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.alignment = .center
        addSubview(bar)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(in parent: NSView?, title: String) {
        guard let parent else { return }
        frame = parent.bounds
        autoresizingMask = [.width, .height]
        label.stringValue = title
        let width = min(320, bounds.width - 40)
        bar.frame = CGRect(x: (bounds.width - width) / 2, y: bounds.midY - 10, width: width, height: 20)
        label.frame = CGRect(x: 0, y: bounds.midY + 14, width: bounds.width, height: 20)
        progress = 0
        parent.addSubview(self)
    }

    func hide() { removeFromSuperview() }

    override func hitTest(_ point: NSPoint) -> NSView? { frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) {}
}
