import AppKit

/// Settings window: delay, both shortcuts, recording format and folder.
/// Every change is saved immediately.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    /// True while a shortcut field is listening, so the app can release its
    /// global hotkeys (otherwise pressing the current combo would trigger a capture).
    var onShortcutRecording: ((Bool) -> Void)?
    var onClose: (() -> Void)?

    private let window: NSWindow
    private let delayField = NSTextField()
    private let delayStepper = NSStepper()
    private let screenshotRecorder = ShortcutRecorder(shortcut: Settings.screenshotShortcut)
    private let recordingRecorder = ShortcutRecorder(shortcut: Settings.recordingShortcut)
    private let formatPopup = NSPopUpButton()
    private let folderLabel = NSTextField(labelWithString: "")

    override init() {
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 480, height: 300),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "KMshot Settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        buildContent()
        load()
        window.center()
    }

    func show() {
        load()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    var isVisible: Bool { window.isVisible }

    func windowWillClose(_ notification: Notification) {
        screenshotRecorder.cancelRecording()
        recordingRecorder.cancelRecording()
        commitDelay(nil)
        onClose?()
    }

    // MARK: - Actions

    @objc private func stepperChanged(_ sender: NSStepper) {
        Settings.captureDelay = sender.integerValue
        delayField.integerValue = Settings.captureDelay
    }

    @objc private func commitDelay(_ sender: Any?) {
        Settings.captureDelay = delayField.integerValue
        delayField.integerValue = Settings.captureDelay
        delayStepper.integerValue = Settings.captureDelay
    }

    @objc private func formatChanged(_ sender: NSPopUpButton) {
        Settings.videoFormat = VideoFormat.allCases[max(sender.indexOfSelectedItem, 0)]
    }

    @objc private func chooseFolder(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.directoryURL = Settings.saveFolder
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Settings.saveFolder = url
            self?.load()
        }
    }

    @objc private func showFolder(_ sender: Any?) {
        let folder = Settings.saveFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc private func restoreDefaults(_ sender: Any?) {
        Settings.captureDelay = Config.defaultCaptureDelay
        Settings.screenshotShortcut = Config.defaultScreenshotShortcut
        Settings.recordingShortcut = Config.defaultRecordingShortcut
        Settings.videoFormat = Config.defaultVideoFormat
        Settings.saveFolder = Config.defaultSaveFolder
        load()
    }

    // MARK: - Content

    private func load() {
        delayField.integerValue = Settings.captureDelay
        delayStepper.integerValue = Settings.captureDelay
        screenshotRecorder.shortcut = Settings.screenshotShortcut
        recordingRecorder.shortcut = Settings.recordingShortcut
        formatPopup.selectItem(at: VideoFormat.allCases.firstIndex(of: Settings.videoFormat) ?? 0)
        folderLabel.stringValue = (Settings.saveFolder.path as NSString).abbreviatingWithTildeInPath
        folderLabel.toolTip = Settings.saveFolder.path
    }

    private func buildContent() {
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = 0
        formatter.maximum = NSNumber(value: Config.maxCaptureDelay)
        delayField.formatter = formatter
        delayField.alignment = .right
        delayField.target = self
        delayField.action = #selector(commitDelay(_:))
        delayField.widthAnchor.constraint(equalToConstant: 44).isActive = true
        delayStepper.minValue = 0
        delayStepper.maxValue = Double(Config.maxCaptureDelay)
        delayStepper.increment = 1
        delayStepper.valueWraps = false
        delayStepper.target = self
        delayStepper.action = #selector(stepperChanged(_:))
        let delayRow = NSStackView(views: [delayField, delayStepper,
                                           NSTextField(labelWithString: "seconds (0 = capture right away)")])
        delayRow.spacing = 6

        screenshotRecorder.onChange = { shortcut in
            guard shortcut != Settings.recordingShortcut else { return false }
            Settings.screenshotShortcut = shortcut
            return true
        }
        recordingRecorder.onChange = { shortcut in
            guard shortcut != Settings.screenshotShortcut else { return false }
            Settings.recordingShortcut = shortcut
            return true
        }
        for recorder in [screenshotRecorder, recordingRecorder] {
            recorder.onRecordingChange = { [weak self] active in self?.onShortcutRecording?(active) }
            recorder.widthAnchor.constraint(equalToConstant: 140).isActive = true
        }

        formatPopup.addItems(withTitles: VideoFormat.allCases.map(\.label))
        formatPopup.target = self
        formatPopup.action = #selector(formatChanged(_:))

        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
        let folderRow = NSStackView(views: [folderLabel,
                                            NSButton(title: "Choose…", target: self, action: #selector(chooseFolder(_:))),
                                            NSButton(title: "Show", target: self, action: #selector(showFolder(_:)))])
        folderRow.spacing = 6

        let hint = NSTextField(wrappingLabelWithString:
            "Click a shortcut, then press the new keys (Esc cancels). ⇧⌘3, ⇧⌘4 and ⇧⌘5 belong to macOS's own screenshot tools.")
        hint.textColor = .secondaryLabelColor
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)

        let grid = NSGridView(views: [
            [label("Delay before capture:"), delayRow],
            [label("Screenshot shortcut:"), screenshotRecorder],
            [label("Recording shortcut:"), recordingRecorder],
            [NSGridCell.emptyContentView, hint],
            [label("Save recordings as:"), formatPopup],
            [label("Save recordings to:"), folderRow],
        ])
        grid.rowSpacing = 10
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        hint.preferredMaxLayoutWidth = 300

        let restore = NSButton(title: "Restore Defaults", target: self, action: #selector(restoreDefaults(_:)))
        let stack = NSStackView(views: [grid, restore])
        stack.orientation = .vertical
        stack.alignment = .trailing
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        return field
    }
}

/// Button that records a key combination when clicked.
final class ShortcutRecorder: NSButton {
    var shortcut: Shortcut { didSet { if monitor == nil { title = shortcut.display } } }
    /// Return false to reject (e.g. already used by the other action).
    var onChange: ((Shortcut) -> Bool)?
    var onRecordingChange: ((Bool) -> Void)?
    private var monitor: Any?
    /// Only one recorder listens at a time, so hotkey suspension stays balanced.
    private static weak var armed: ShortcutRecorder?

    init(shortcut: Shortcut) {
        self.shortcut = shortcut
        super.init(frame: .zero)
        bezelStyle = .rounded
        title = shortcut.display
        target = self
        action = #selector(toggle(_:))
        setButtonType(.momentaryPushIn)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func toggle(_ sender: Any?) {
        if monitor == nil { beginRecording() } else { cancelRecording() }
    }

    private func beginRecording() {
        Self.armed?.cancelRecording()
        Self.armed = self
        title = "Type shortcut…"
        onRecordingChange?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event)
            return nil                                       // swallow everything while recording
        }
    }

    func cancelRecording() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        if Self.armed === self { Self.armed = nil }
        title = shortcut.display
        onRecordingChange?(false)
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53, flags.intersection([.command, .control, .option, .shift]).isEmpty {
            cancelRecording()                                // Esc
            return
        }
        guard let key = Shortcut.keyName(keyCode: Int(event.keyCode),
                                         characters: event.characters(byApplyingModifiers: [])) else {
            NSSound.beep()
            return
        }
        let candidate = Shortcut(keyCode: UInt32(event.keyCode), modifiers: Shortcut.carbonModifiers(flags), key: key)
        guard candidate.isUsableGlobally, onChange?(candidate) != false else {
            NSSound.beep()
            return
        }
        shortcut = candidate
        cancelRecording()
    }
}
