import AppKit

extension AppDelegate: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(cancelPendingCapture) { return countdown != nil }
        return true
    }

    func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        let items = [
            item("Capture Area (\(Settings.screenshotShortcut.display))", #selector(startCapture)),
            item("Record Area (\(Settings.recordingShortcut.display))", #selector(toggleRecording)),
            item("Cancel Pending Capture", #selector(cancelPendingCapture)),
            .separator(),
            item("Open Recordings Folder", #selector(openRecordingsFolder)),
            item("Settings…", #selector(showSettings), key: ","),
            .separator(),
            NSMenuItem(title: "Quit KMshot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ]
        items.forEach(menu.addItem)
        return menu
    }

    /// Right-click on the Dock icon. A plain click takes a screenshot.
    func makeDockMenu() -> NSMenu {
        let menu = NSMenu()
        [item("Capture Area", #selector(startCapture)),
         item("Record Area", #selector(toggleRecording)),
         item("Settings…", #selector(showSettings))].forEach(menu.addItem)
        return menu
    }

    /// Never shown (accessory app), but gives text fields ⌘X/⌘C/⌘V/⌘A.
    func makeMainMenu() -> NSMenu {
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

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }
}
