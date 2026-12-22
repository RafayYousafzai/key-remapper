import SwiftUI
import AppKit
import ApplicationServices
import KeyRemapperCore

@MainActor
final class KeyRemapperAppDelegate: NSObject, NSApplicationDelegate {
    private let statusBarController = StatusBarPanelController()
    private var mainWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if MoveToApplications.offerIfNeeded() { return }

        let env = AppEnvironment.shared
        statusBarController.setup { [weak self] dismissPanel in
            MenuBarPanelView(
                env: env,
                ruleStore: env.ruleStore,
                permissions: env.permissionManager,
                onOpenSettings: {
                    dismissPanel()
                    self?.openMainWindow()
                },
                onDismiss: dismissPanel,
                onLayoutChanged: {
                    DispatchQueue.main.async { self?.statusBarController.syncPanelSize() }
                }
            )
        }

        if !AXIsProcessTrusted() {
            openMainWindow()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openMainWindow()
        return true
    }

    /// The window is made only when it's asked for (the panel, opening the app again, or a missing
    /// permission), so nothing opens at login.
    func openMainWindow() {
        let window = mainWindow ?? makeMainWindow()
        mainWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeMainWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "KeyRemapper"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentViewController = NSHostingController(rootView: MainWindowView(env: .shared))
        window.setContentSize(NSSize(width: 650, height: 540))
        window.center()
        window.setFrameAutosaveName("MainWindow")
        return window
    }
}

/// Plain AppKit start, like the other BarKit apps: any SwiftUI scene opens a window at launch.
@main
enum KeyRemapperMain {
    @MainActor private static var retainedDelegate: KeyRemapperAppDelegate?

    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = KeyRemapperAppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        app.mainMenu = makeMainMenu()
        app.run()
    }

    /// Never visible (there is no Dock icon), but it is what makes ⌘C, ⌘V, ⌘W and ⌘Q work.
    @MainActor
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        add("KeyRemapper", [("Quit KeyRemapper", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [
            ("Undo", Selector(("undo:")), "z"),
            ("Redo", Selector(("redo:")), "Z"),
            ("Cut", #selector(NSText.cut(_:)), "x"),
            ("Copy", #selector(NSText.copy(_:)), "c"),
            ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a")
        ])
        add("Window", [
            ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            ("Close", #selector(NSWindow.performClose(_:)), "w")
        ])
        return main
    }
}
