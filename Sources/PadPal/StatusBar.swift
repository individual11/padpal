import AppKit
import Combine
import SwiftUI

/// Starts the menu-bar app. An AppKit status item rather than SwiftUI's MenuBarExtra, because
/// MenuBarExtra can't tell a right-click from a left-click: left-click opens the panel,
/// right-click (or Control-click) opens a menu with About, Settings and Quit.
enum PadPalApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState!
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var watch: AnyCancellable?

    func applicationDidFinishLaunching(_ note: Notification) {
        state = AppState()
        NSApp.mainMenu = makeMainMenu()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = menuBarGlyphEmpty
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("PadPal")
        }
        watch = state.$connected.sink { [weak self] up in
            self?.item.button?.image = up ? menuBarGlyph : menuBarGlyphEmpty
        }

        let host = NSHostingController(rootView: PadView(state: state))
        host.sizingOptions = [.preferredContentSize]   // the popover follows the panel's height as notices come and go
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            showMenu(from: sender)
        } else {
            togglePanel(from: sender)
        }
    }

    private func togglePanel(from button: NSStatusBarButton) {
        if popover.isShown { popover.performClose(nil); return }
        state.refreshPermissions()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    private func showMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        menu.addItem(menuItem("About PadPal", #selector(about)))
        menu.addItem(menuItem("Settings…", #selector(settings), key: ","))
        menu.addItem(.separator())
        menu.addItem(menuItem("Edit Layouts…", #selector(editLayouts)))
        menu.addItem(.separator())
        menu.addItem(menuItem("Quit PadPal", #selector(NSApplication.terminate(_:)), key: "q", target: NSApp))
        // Shown under the icon, like any other menu-bar menu.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
    }

    private func menuItem(_ title: String, _ action: Selector, key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = target ?? self
        return i
    }

    @objc private func about() { popover.performClose(nil); state.showAbout() }
    @objc private func settings() { popover.performClose(nil); state.openSettings() }
    @objc private func editLayouts() { popover.performClose(nil); state.openEditor() }

    /// The menu bar shown while the editor or another window is in front. Without an Edit menu,
    /// Command-C, Command-V and Command-Z would do nothing in the editor's text fields.
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu()
        app.addItem(menuItem("About PadPal", #selector(about)))
        app.addItem(.separator())
        app.addItem(menuItem("Settings…", #selector(settings), key: ","))
        app.addItem(.separator())
        app.addItem(withTitle: "Hide PadPal", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(.separator())
        app.addItem(withTitle: "Quit PadPal", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(app, "PadPal"))

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu(edit, "Edit"))

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        main.addItem(submenu(window, "Window"))
        NSApp.windowsMenu = window
        return main
    }

    private func submenu(_ menu: NSMenu, _ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = menu
        return i
    }
}
