import AppKit
import AVFoundation
import CoreServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    enum Mode { case screenshot, recording }

    var statusItem: NSStatusItem?
    private var screenshotHotKey: HotKey?
    private var recordingHotKey: HotKey?
    private var hotKeysSuspended = false
    private var registeredShortcuts: (Shortcut, Shortcut)?
    private var selection: SelectionController?
    private(set) var countdown: CountdownController?
    private var recording: RecordingController?
    private var editors: [CaptureEditor] = []
    private var settingsWindow: SettingsWindowController?
    private var previousApp: NSRunningApplication?
    /// Most recent other app to be frontmost. Clicking KMshot in the Dock
    /// activates KMshot, so "frontmost" alone can't tell where to return focus.
    private var lastExternalApp: NSRunningApplication?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `brew services` execs the binary directly, bypassing LaunchServices'
        // single-instance handling; a second copy would fight over the hotkeys.
        if Self.anotherInstanceIsRunning() {
            NSLog("KMshot: another instance is already running; exiting")
            NSApp.terminate(nil)
            return
        }
        Self.removeLeftoverRecordings()
        let quietLaunch = Self.launchedAsLoginItem() || CommandLine.arguments.contains(Config.quietLaunchFlag)
        NSApp.mainMenu = makeMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        setStatusItemRecording(false)
        trackExternalApps()
        registerHotKeys()
        observers.append(NotificationCenter.default.addObserver(forName: Settings.didChange, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        })
        if !CGPreflightScreenCaptureAccess() {
            CGRequestScreenCaptureAccess()
        } else if !quietLaunch {
            startCapture()                 // opened from Dock/Finder/Spotlight: behave like Screenshot.app
        }
    }

    /// Clicking KMshot in the Dock (or opening it again) while it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        startCapture()
        return false
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { makeDockMenu() }

    // MARK: - Capture flow: select -> countdown -> capture/record -> edit

    @objc func startCapture() { begin(.screenshot) }

    /// Starts a recording, or stops the one in progress.
    @objc func toggleRecording() { begin(.recording) }

    @objc func stopRecording() { recording?.stop() }

    @objc func cancelPendingCapture() {
        countdown?.cancel()
        countdown = nil
        hideIfIdle()
    }

    private func begin(_ mode: Mode) {
        if let countdown {                 // pressed again mid-countdown: go now
            countdown.fireNow()
            return
        }
        if let recording {                 // any trigger while recording stops it
            recording.stop()
            return
        }
        guard selection == nil else { return }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? lastExternalApp : front
        let controller = SelectionController { [weak self] request in self?.selectionFinished(request, mode: mode) }
        selection = controller
        // Wrap up editors left open in the background (copy / save them as a
        // close would) so they don't resurface under the new selection.
        finishOpenEditors()
        controller.begin()
    }

    private func finishOpenEditors() {
        let open = editors
        open.forEach { $0.finishForNewCapture() }
    }

    private func selectionFinished(_ request: CaptureRequest?, mode: Mode) {
        selection = nil
        returnFocusToPreviousApp()
        guard let request else {
            hideIfIdle()
            return
        }
        let controller = CountdownController(request: request, seconds: Settings.captureDelay) { [weak self] in
            self?.countdownFired(request, mode: mode)
        }
        countdown = controller
        controller.start()
    }

    private func countdownFired(_ request: CaptureRequest, mode: Mode) {
        countdown = nil
        switch mode {
        case .screenshot: takeScreenshot(request)
        case .recording: startRecording(request)
        }
    }

    private func takeScreenshot(_ request: CaptureRequest) {
        Task { @MainActor in
            do {
                let image = try await ScreenCapturer.capture(request)
                self.openEditor(image: image, request: request)
            } catch {
                NSLog("KMshot: capture failed: \(error)")
                self.showCaptureError(error)
            }
        }
    }

    private func openEditor(image: CGImage, request: CaptureRequest) {
        Clipboard.copy(image, pointSize: request.rect.size)
        let editor = EditorController(image: image, pointSize: request.rect.size,
                                      visibleFrame: request.visibleFrame) { [weak self] closed in
            self?.editorClosed(closed)
        }
        editors.append(editor)
        editor.show()
    }

    // MARK: - Recording

    private func startRecording(_ request: CaptureRequest) {
        let controller = RecordingController(request: request) { [weak self] result in
            self?.recordingFinished(result, request: request)
        }
        recording = controller
        setStatusItemRecording(true)
        controller.start()
    }

    private func recordingFinished(_ result: Result<Recording, Error>, request: CaptureRequest) {
        recording = nil
        setStatusItemRecording(false)
        switch result {
        case let .success(recorded):
            Task { @MainActor in await self.openVideoEditor(recorded, request: request) }
            return
        case .failure(is CancellationError):
            break                                // stopped before recording began
        case let .failure(error as RecordingError):
            NSLog("KMshot: recording failed: \(error)")
            showAlert(title: "Recording failed", text: error.localizedDescription)
        case let .failure(error):
            NSLog("KMshot: recording failed: \(error)")
            showCaptureError(error)
        }
        hideIfIdle()
    }

    private func openVideoEditor(_ recorded: Recording, request: CaptureRequest) async {
        do {
            let duration = try await AVURLAsset(url: recorded.url).load(.duration).seconds
            let editor = VideoEditorController(recording: recorded, duration: duration,
                                               visibleFrame: request.visibleFrame) { [weak self] closed in
                self?.editorClosed(closed)
            }
            editor.onNeedsAttention = { [weak self] in self?.hideIfIdle() }
            editors.append(editor)
            editor.show()
        } catch {
            NSLog("KMshot: can't open recording: \(error)")
            try? FileManager.default.removeItem(at: recorded.url)
            showAlert(title: "Can't open the recording", text: error.localizedDescription)
            hideIfIdle()
        }
    }

    private func editorClosed(_ editor: CaptureEditor) {
        editors.removeAll { $0 === editor }
        hideIfIdle()
    }

    /// Hands focus back (so ⌘V works right away) once nothing of ours is in
    /// use. An editor whose background save failed is shown again instead.
    private func hideIfIdle() {
        guard selection == nil, countdown == nil, recording == nil else { return }
        if let failed = editors.first(where: { $0.needsAttention }) {
            failed.show()
            return
        }
        guard editors.isEmpty, settingsWindow?.isVisible != true else { return }
        NSApp.hide(nil)
    }

    private func returnFocusToPreviousApp() {
        guard let previousApp, !previousApp.isTerminated else { return }
        NSApp.yieldActivation(to: previousApp)
        previousApp.activate()
    }

    // MARK: - Settings & hotkeys

    @objc func showSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController()
            controller.onShortcutRecording = { [weak self] active in self?.setHotKeysSuspended(active) }
            controller.onClose = { [weak self] in
                Task { @MainActor in self?.hideIfIdle() }       // after the window is fully gone
            }
            settingsWindow = controller
        }
        settingsWindow?.show()
    }

    @objc func openRecordingsFolder() {
        let folder = Settings.saveFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    private func settingsChanged() {
        if statusItem?.menu != nil { statusItem?.menu = makeStatusMenu() }   // titles show shortcuts
        let current = (Settings.screenshotShortcut, Settings.recordingShortcut)
        if !hotKeysSuspended, registeredShortcuts.map({ $0 != current }) ?? true { registerHotKeys() }
    }

    private func setHotKeysSuspended(_ suspended: Bool) {
        hotKeysSuspended = suspended
        if suspended {
            screenshotHotKey = nil
            recordingHotKey = nil
            registeredShortcuts = nil
        } else {
            registerHotKeys()
        }
    }

    private func registerHotKeys() {
        screenshotHotKey = nil                  // release before re-registering the same combos
        recordingHotKey = nil
        let shot = Settings.screenshotShortcut, rec = Settings.recordingShortcut
        screenshotHotKey = HotKey(shortcut: shot) { [weak self] in self?.startCapture() }
        recordingHotKey = rec == shot ? nil : HotKey(shortcut: rec) { [weak self] in self?.toggleRecording() }
        registeredShortcuts = (shot, rec)

        var unavailable: [String] = []
        if screenshotHotKey == nil { unavailable.append("\(shot.display) (screenshot)") }
        if recordingHotKey == nil { unavailable.append("\(rec.display) (recording)") }
        if !unavailable.isEmpty {
            showAlert(title: "Shortcut unavailable",
                      text: "Another app has claimed \(unavailable.joined(separator: " and ")). "
                          + "Pick another in KMshot Settings, or use the Dock or menu-bar icon.")
        }
    }

    // MARK: - Status item

    private func setStatusItemRecording(_ isRecording: Bool) {
        guard let statusItem, let button = statusItem.button else { return }
        let symbol = isRecording ? "stop.circle.fill" : "camera.viewfinder"
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: isRecording ? "Stop recording" : "KMshot")
        icon?.isTemplate = true
        button.image = icon
        button.contentTintColor = isRecording ? .systemRed : nil
        button.toolTip = isRecording ? "Click to stop recording" : nil
        if isRecording {
            statusItem.menu = nil              // a plain click stops the recording
            button.target = self
            button.action = #selector(stopRecording)
        } else {
            button.action = nil
            statusItem.menu = makeStatusMenu()
        }
    }

    // MARK: - Launch helpers

    private static func anotherInstanceIsRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != ownPID && !$0.isTerminated }
    }

    private static func launchedAsLoginItem() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
    }

    /// Raw recordings from a session that crashed or was force-quit.
    private static func removeLeftoverRecordings() {
        let dir = RecordingFiles.temporaryRecordingURL().deletingLastPathComponent()
        try? FileManager.default.removeItem(at: dir)
    }

    private func trackExternalApps() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ownPID {
            lastExternalApp = front
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ownPID else { return }
            MainActor.assumeIsolated { self?.lastExternalApp = app }
        })
    }

    // MARK: - Alerts

    func showCaptureError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Capture failed"
        alert.informativeText = """
            \(error.localizedDescription)

            KMshot needs Screen Recording permission: System Settings → Privacy & Security → \
            Screen & System Audio Recording. Enable KMshot, then quit and relaunch it.
            """
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func showAlert(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
