import AppKit

extension NSMenu {
    ///
    /// The items have no target, so AppKit looks for one along the responder chain, which
    /// coordinators are part of. `newBook(_:)` is a method of the coordinator of the library, and the
    /// item is enabled only while that is in the key window. `newWindow(_:)` and `signOut(_:)` belong
    /// to the coordinator of the app, and work without a window too.
    ///
    @MainActor
    static func makeMainMenu() -> NSMenu {
        let applicationName = ProcessInfo.processInfo.processName
        let mainMenu = NSMenu()
        mainMenu.addSubmenu(titled: applicationName, items: [
            NSMenuItem(title: "About \(applicationName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "Hide \(applicationName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            NSMenuItem(title: "Quit \(applicationName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ])
        mainMenu.addSubmenu(titled: "File", items: [
            NSMenuItem(title: "New Window", action: #selector(ExampleAppCoordinator.newWindow(_:)), keyEquivalent: "n"),
            NSMenuItem(title: "New Book…", action: #selector(LibraryCoordinator.newBook(_:)), keyEquivalent: "N"),
            .separator(),
            NSMenuItem(title: "Sign Out in Every Window", action: #selector(ExampleAppCoordinator.signOut(_:)), keyEquivalent: ""),
            .separator(),
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
        ])
        mainMenu.addSubmenu(titled: "Edit", items: [
            NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
            NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"),
            .separator(),
            NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"),
            NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"),
        ])
        NSApplication.shared.windowsMenu = mainMenu.addSubmenu(titled: "Window", items: [
            NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"),
            NSMenuItem(title: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""),
        ])
        return mainMenu
    }

    @discardableResult
    private func addSubmenu(titled title: String, items: [NSMenuItem]) -> NSMenu {
        let submenu = NSMenu(title: title)
        submenu.items = items
        let submenuItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        submenuItem.submenu = submenu
        addItem(submenuItem)
        return submenu
    }
}
