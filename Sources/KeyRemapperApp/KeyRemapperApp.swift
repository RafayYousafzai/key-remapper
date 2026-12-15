import SwiftUI
import AppKit
import ApplicationServices
import KeyRemapperCore

@MainActor
final class KeyRemapperAppDelegate: NSObject, NSApplicationDelegate {
    private let statusBarController = StatusBarPanelController()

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

    func openMainWindow() {
        EnvironmentValues().openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            for window in NSApp.windows where window.title == "KeyRemapper" || window.identifier?.rawValue.contains("main") == true {
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
            }
        }
    }
}

@main
struct KeyRemapperApp: App {
    @NSApplicationDelegateAdaptor(KeyRemapperAppDelegate.self) private var appDelegate
    private let env = AppEnvironment.shared

    var body: some Scene {
        Window("KeyRemapper", id: "main") {
            MainWindowView(env: env)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 650, height: 540)
    }
}
