import SwiftUI
import AppKit

/// Real behind-window macOS backdrop blur with native continuous CALayer corner masking
/// so WindowServer's backdrop blur and window shadow follow the 26pt rounded shape with zero square edges.
struct BehindWindowBlurView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var cornerRadius: CGFloat = 26

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.isEmphasized = true
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.layer?.cornerRadius = cornerRadius
        nsView.layer?.cornerCurve = .continuous
        nsView.layer?.masksToBounds = true
    }
}

private final class FloatingGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class StatusBarPanelController: NSObject {
    private var statusItem: NSStatusItem?
    private var panel: FloatingGlassPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?

    func setup<Content: View>(@ViewBuilder content: @escaping (_ dismiss: @escaping () -> Void) -> Content) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "command.circle", accessibilityDescription: "KeyRemapper")
            img?.isTemplate = true
            button.image = img
            button.target = self
            button.action = #selector(togglePanel)
        }
        self.statusItem = item

        let hostingView = NSHostingView(rootView: content { [weak self] in
            self?.closePanel()
        })
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = FloatingGlassPanel(
            contentRect: NSRect(x: 0, y: 0, width: 344, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.contentView = hostingView

        self.panel = panel
    }

    @objc func togglePanel() {
        guard let panel else { return }
        if panel.isVisible {
            closePanel()
        } else {
            openPanel()
        }
    }

    func openPanel() {
        guard let panel, let button = statusItem?.button, let buttonWindow = button.window else { return }

        panel.contentView?.layoutSubtreeIfNeeded()
        let fittingSize = panel.contentView?.fittingSize ?? NSSize(width: 344, height: 280)
        let width: CGFloat = 344
        let height = max(180, fittingSize.height)

        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonScreenRect = buttonWindow.convertToScreen(buttonRectInWindow)

        var originX = round(buttonScreenRect.midX - (width / 2))
        let originY = round(buttonScreenRect.minY - height - 8)

        if let screen = buttonWindow.screen ?? NSScreen.main {
            let minX = screen.visibleFrame.minX + 8
            let maxX = screen.visibleFrame.maxX - width - 8
            originX = min(max(originX, minX), maxX)
        }

        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        panel.invalidateShadow()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }

        button.highlight(true)
        installDismissMonitors()
    }

    func closePanel() {
        removeDismissMonitors()
        statusItem?.button?.highlight(false)
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.closePanel()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            if event.type == .keyDown && event.keyCode == 53 {
                self.closePanel()
                return nil
            }
            if (event.type == .leftMouseDown || event.type == .rightMouseDown),
               event.window !== panel,
               event.window !== self.statusItem?.button?.window {
                self.closePanel()
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
