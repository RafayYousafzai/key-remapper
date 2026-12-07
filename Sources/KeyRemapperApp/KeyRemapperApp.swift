import SwiftUI
import AppKit
import ApplicationServices
import KeyRemapperCore

@MainActor
final class KeyRemapperAppDelegate: NSObject, NSApplicationDelegate {
    private let statusBarController = StatusBarPanelController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let env = AppEnvironment.shared
        statusBarController.setup { [weak self] dismissPanel in
            StatusBarGlassPopoverView(
                env: env,
                onOpenSettings: {
                    dismissPanel()
                    self?.openMainWindow()
                },
                onDismiss: dismissPanel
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
    @ObservedObject private var env = AppEnvironment.shared

    var body: some Scene {
        Window("KeyRemapper", id: "main") {
            MainWindowView(env: env)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 650, height: 540)
    }
}

// MARK: - Sound-Panel-Inspired Frosted Glass Top Panel

struct StatusBarGlassPopoverView: View {
    @ObservedObject var env: AppEnvironment
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void

    private var totalRulesCount: Int {
        env.ruleStore.rules.count
    }

    private var activeRulesCount: Int {
        env.ruleStore.rules.filter(\.isEnabled).count
    }

    private var displayedRules: [MappingRule] {
        // Show enabled rules first, then disabled ones, up to 5 compact rows
        let sorted = env.ruleStore.rules.sorted { lhs, rhs in
            if lhs.isEnabled != rhs.isEnabled { return lhs.isEnabled && !rhs.isEnabled }
            return lhs.createdAt < rhs.createdAt
        }
        return Array(sorted.prefix(5))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 1. Top Frosted Card (mirrors Sound's header + pill control card)
            topControlCard

            // 2. Middle "Shortcuts" Section (mirrors Sound's "Applications" section)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Shortcuts")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))

                    Spacer()

                    if totalRulesCount > 5 {
                        Button("See All (\(totalRulesCount))") {
                            onOpenSettings()
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.50))
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)

                shortcutsInnerCard
            }

            // 3. Minimal Bottom Footer (mirrors "Double-click any slider to reset" + ⚙️ ⌄)
            HStack(alignment: .center) {
                Text("Press ⌃⌥⌘⎋ anytime to pause")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))

                Spacer()

                Menu {
                    Button {
                        onOpenSettings()
                    } label: {
                        Label("Open KeyRemapper…", systemImage: "macwindow")
                    }

                    Button {
                        env.ruleStore.isEngineEnabled.toggle()
                        if env.ruleStore.isEngineEnabled {
                            _ = env.engine.start()
                        }
                    } label: {
                        Label(
                            env.ruleStore.isEngineEnabled ? "Pause All Shortcuts" : "Resume Shortcuts",
                            systemImage: env.ruleStore.isEngineEnabled ? "pause.circle" : "play.circle"
                        )
                    }

                    if !env.permissionManager.isAccessibilityGranted {
                        Divider()
                        Button {
                            onDismiss()
                            env.permissionManager.requestAccessibilityPermission()
                        } label: {
                            Label("Allow Accessibility Access…", systemImage: "hand.raised")
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Label("Quit KeyRemapper", systemImage: "power")
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.horizontal, 6)
            .padding(.top, 2)
        }
        .padding(14)
        .frame(width: 344)
        .background(
            ZStack {
                BehindWindowBlurView(material: .hudWindow)
                Color(red: 0.13, green: 0.15, blue: 0.20).opacity(0.48)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.24), .white.opacity(0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Top Control Card

    private var topControlCard: some View {
        let isReady = env.permissionManager.isAccessibilityGranted
        let isOn = env.ruleStore.isEngineEnabled && isReady

        return VStack(alignment: .leading, spacing: 14) {
            // Top Row: Title on Left, Mode / Status on Right
            HStack(spacing: 8) {
                Text("KeyRemapper")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                Button {
                    if !isReady {
                        onDismiss()
                        env.permissionManager.requestAccessibilityPermission()
                    } else {
                        withAnimation(.snappy(duration: 0.2)) {
                            env.ruleStore.isEngineEnabled.toggle()
                            if env.ruleStore.isEngineEnabled {
                                _ = env.engine.start()
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: !isReady ? "exclamationmark.shield.fill" : (isOn ? "bolt.horizontal.circle.fill" : "pause.circle.fill"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(!isReady ? .orange : .white.opacity(0.88))
                        Text(!isReady ? "Allow Access" : (isOn ? "Global Active" : "Paused"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.92))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
                .buttonStyle(.plain)
            }

            // Second Row: Circular Icon + Sleek Pill Track + Count/Status (mirrors Sound slider row)
            HStack(spacing: 12) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        env.ruleStore.isEngineEnabled.toggle()
                        if env.ruleStore.isEngineEnabled {
                            _ = env.engine.start()
                        }
                    }
                } label: {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(isOn ? 0.20 : 0.10))
                            .frame(width: 32, height: 32)
                        Image(systemName: isOn ? "command" : "slash.circle")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(isOn ? 0.95 : 0.55))
                    }
                }
                .buttonStyle(.plain)

                // Sleek capsule meter / interactive toggle bar matching Sound's white pill track
                GeometryReader { geo in
                    let fraction: CGFloat = {
                        guard isOn else { return 0.0 }
                        guard totalRulesCount > 0 else { return 0.18 }
                        return max(0.18, CGFloat(activeRulesCount) / CGFloat(totalRulesCount))
                    }()

                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(.white.opacity(0.14))

                        if fraction > 0 {
                            Capsule(style: .continuous)
                                .fill(.white.opacity(0.94))
                                .frame(width: max(22, geo.size.width * fraction))
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture {
                        withAnimation(.snappy(duration: 0.22)) {
                            env.ruleStore.isEngineEnabled.toggle()
                            if env.ruleStore.isEngineEnabled {
                                _ = env.engine.start()
                            }
                        }
                    }
                }
                .frame(height: 22)

                Text(isOn ? "\(activeRulesCount)/\(totalRulesCount)" : "Off")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(minWidth: 34, alignment: .trailing)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.white.opacity(0.075))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.11), lineWidth: 1)
        )
    }

    // MARK: - Shortcuts Inner Glass Card

    @ViewBuilder
    private var shortcutsInnerCard: some View {
        if displayedRules.isEmpty {
            HStack(spacing: 12) {
                Image(systemName: "command")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.38))
                Text("No shortcuts configured")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.white.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.white.opacity(0.09), lineWidth: 1)
            )
        } else {
            VStack(spacing: 2) {
                ForEach(displayedRules) { rule in
                    PopoverShortcutRow(
                        rule: rule,
                        onToggle: {
                            withAnimation(.snappy(duration: 0.18)) {
                                env.ruleStore.toggleRule(id: rule.id)
                            }
                        },
                        onRunQuickAction: {
                            env.actionExecutor.executeQuickAction(for: rule)
                        }
                    )
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.white.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.white.opacity(0.09), lineWidth: 1)
            )
        }
    }
}

private struct PopoverShortcutRow: View {
    let rule: MappingRule
    let onToggle: () -> Void
    let onRunQuickAction: () -> Void

    @State private var isHovered = false

    private var titleText: String {
        let trimmed = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !trimmed.contains("→") {
            return trimmed
        }
        return rule.action.conciseTargetDisplay.text
    }

    var body: some View {
        HStack(spacing: 10) {
            // Monochrome circular icon matching the unified Sound panel aesthetic
            ZStack {
                Circle()
                    .fill(.white.opacity(rule.isEnabled ? 0.16 : 0.07))
                    .frame(width: 28, height: 28)

                Image(systemName: rule.action.category.systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(rule.isEnabled ? 0.92 : 0.40))
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(titleText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(rule.isEnabled ? 0.92 : 0.45))
                    .lineLimit(1)

                Text(rule.trigger.displayString)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if rule.action.category.isQuickAction && rule.isEnabled {
                Button {
                    onRunQuickAction()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.80))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Run Quick Action")
            }

            // Sleek compact pill toggle (no clunky giant blue NSSwitch!)
            Button {
                onToggle()
            } label: {
                ZStack(alignment: rule.isEnabled ? .trailing : .leading) {
                    Capsule(style: .continuous)
                        .fill(.white.opacity(rule.isEnabled ? 0.88 : 0.15))
                        .frame(width: 34, height: 19)

                    Circle()
                        .fill(rule.isEnabled ? Color(white: 0.14) : Color.white.opacity(0.65))
                        .frame(width: 15, height: 15)
                        .padding(.horizontal, 2)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.white.opacity(isHovered ? 0.08 : 0.0))
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
