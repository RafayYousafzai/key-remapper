import SwiftUI
import AppKit

/// Real behind-window blur, used by the main window's backdrop.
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
    }
}

/// Menu bar item + Liquid Glass panel, built the same way as ClipBar, PulseBar and RecBar
/// (NSGlassEffectView on macOS 26+, HUD blur fallback, hairline rim, exterior-only shadow).
@MainActor
final class StatusBarPanelController: NSObject {
    private var statusItem: NSStatusItem?
    private var glass: GlassWindow<AnyView>?
    private var globalClickMonitor: Any?
    private var isPanelVisible = false

    func setup<Content: View>(@ViewBuilder content: @escaping (_ dismiss: @escaping () -> Void) -> Content) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let img = NSImage(systemSymbolName: "command.circle", accessibilityDescription: "KeyRemapper")
            img?.isTemplate = true
            button.image = img
            button.target = self
            button.action = #selector(togglePanel)
        }
        statusItem = item

        let root = AnyView(content { [weak self] in self?.closePanel() })
        let glass = GlassWindow(rootView: root, cornerRadius: 22, level: .statusBar)
        glass.panel.onEscapePressed = { [weak self] in self?.closePanel() }
        self.glass = glass
    }

    @objc func togglePanel() {
        isPanelVisible ? closePanel() : openPanel()
    }

    func openPanel() {
        guard let glass, let button = statusItem?.button else { return }
        glass.place(cardFrame: cardFrame(below: button))
        glass.show(makeKey: true, animated: false)
        isPanelVisible = true
        button.highlight(true)
        installDismissMonitor()
    }

    func closePanel() {
        guard isPanelVisible else { return }
        isPanelVisible = false
        statusItem?.button?.highlight(false)
        removeDismissMonitor()
        glass?.hide(animated: false)
    }

    /// Re-fits the panel after its content changes height.
    func syncPanelSize() {
        guard isPanelVisible, let glass, let button = statusItem?.button else { return }
        let frame = cardFrame(below: button)
        if abs(frame.height - glass.cardFrame.height) > 0.5 { glass.place(cardFrame: frame) }
    }

    private func cardFrame(below button: NSStatusBarButton) -> NSRect {
        guard let glass else { return .zero }
        let size = glass.fittingCardSize()
        guard let window = button.window else { return NSRect(origin: .zero, size: size) }
        let buttonRect = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screenFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        var x = (buttonRect.midX - size.width / 2).rounded()
        x = min(x, screenFrame.maxX - size.width - 8)
        x = max(x, screenFrame.minX + 8)
        let y = (buttonRect.minY - size.height - GlassWindow<AnyView>.marginTop).rounded()
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    private func installDismissMonitor() {
        removeDismissMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            let location = NSEvent.mouseLocation
            Task { @MainActor [weak self] in
                guard let self, self.isPanelVisible, let glass = self.glass else { return }
                if glass.panel.frame.contains(location) { return }
                if let button = self.statusItem?.button, let w = button.window,
                   w.convertToScreen(button.convert(button.bounds, to: nil)).insetBy(dx: -4, dy: -4).contains(location) {
                    return
                }
                self.closePanel()
            }
        }
    }

    private func removeDismissMonitor() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
    }
}
