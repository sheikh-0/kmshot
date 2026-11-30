import AppKit
import CoreServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?
    private var selection: SelectionController?
    private var countdown: CountdownController?
    private var editors: [EditorController] = []
    private var previousApp: NSRunningApplication?
    /// Most recent other app to be frontmost. Clicking KMshot in the Dock
    /// activates KMshot, so "frontmost" alone can't tell where to return focus.
    private var lastExternalApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `brew services` execs the binary directly, bypassing LaunchServices'
        // single-instance handling; a second copy would fight over the hotkey.
        if Self.anotherInstanceIsRunning() {
            NSLog("KMshot: another instance is already running; exiting")
            NSApp.terminate(nil)
            return
        }
        let quietLaunch = Self.launchedAsLoginItem() || CommandLine.arguments.contains(Config.quietLaunchFlag)
        NSApp.mainMenu = makeMainMenu()
        statusItem = makeStatusItem()
        trackExternalApps()
        hotKey = HotKey(keyCode: Config.hotKeyCode, modifiers: Config.hotKeyModifiers) { [weak self] in
            self?.startCapture()
        }
        if hotKey == nil {
            showAlert(title: "Hotkey \(Config.hotKeyDisplay) is unavailable",
                      text: "Another app has claimed it. Click KMshot in the Dock or use the menu-bar icon.")
        }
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

    private func trackExternalApps() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != ownPID {
            lastExternalApp = front
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ownPID else { return }
            MainActor.assumeIsolated { self?.lastExternalApp = app }
        }
    }

    // MARK: - Capture flow: select -> countdown -> capture -> edit

    @objc func startCapture() {
        if let countdown {                 // pressed again mid-countdown: capture now
            countdown.fireNow()
            return
        }
        guard selection == nil else { return }
        let front = NSWorkspace.shared.frontmostApplication
        previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? lastExternalApp : front
        let controller = SelectionController { [weak self] request in self?.selectionFinished(request) }
        selection = controller
        controller.begin()
    }

    @objc func cancelPendingCapture() {
        countdown?.cancel()
        countdown = nil
    }

    private func selectionFinished(_ request: CaptureRequest?) {
        selection = nil
        returnFocusToPreviousApp()
        guard let request else { return }
        let controller = CountdownController(request: request, seconds: Config.captureDelaySeconds) { [weak self] in
            self?.countdownFired(request)
        }
        countdown = controller
        controller.start()
    }

    private func countdownFired(_ request: CaptureRequest) {
        countdown = nil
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

    private func editorClosed(_ editor: EditorController) {
        editors.removeAll { $0 === editor }
        if editors.isEmpty { NSApp.hide(nil) }   // hand focus back so ⌘V works right away
    }

    private func returnFocusToPreviousApp() {
        guard let previousApp, !previousApp.isTerminated else { return }
        NSApp.yieldActivation(to: previousApp)
        previousApp.activate()
    }

    // MARK: - Menus

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(cancelPendingCapture) { return countdown != nil }
        return true
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "KMshot")
        icon?.isTemplate = true
        item.button?.image = icon

        let menu = NSMenu()
        let capture = NSMenuItem(title: "Capture Area (\(Config.hotKeyDisplay))",
                                 action: #selector(startCapture), keyEquivalent: "")
        let cancel = NSMenuItem(title: "Cancel Pending Capture", action: #selector(cancelPendingCapture),
                                keyEquivalent: "")
        let quit = NSMenuItem(title: "Quit KMshot", action: #selector(NSApplication.terminate(_:)),
                              keyEquivalent: "q")
        [capture, cancel].forEach { $0.target = self }
        [capture, cancel, .separator(), quit].forEach(menu.addItem)
        item.menu = menu
        return item
    }

    /// Never shown (accessory app), but gives text fields ⌘X/⌘C/⌘V/⌘A.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit KMshot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        [appItem, editItem].forEach(main.addItem)
        return main
    }

    // MARK: - Alerts

    private func showCaptureError(_ error: Error) {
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

    private func showAlert(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
