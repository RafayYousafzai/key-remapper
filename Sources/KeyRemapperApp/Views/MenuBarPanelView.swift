import SwiftUI
import AppKit
import KeyRemapperCore

/// The menu bar panel: master switch, the first few shortcuts, and quick access to settings.
struct MenuBarPanelView: View {
    @ObservedObject var env: AppEnvironment
    @ObservedObject var ruleStore: RuleStore
    @ObservedObject var permissions: PermissionManager
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void
    var onLayoutChanged: () -> Void = {}

    private static let maxRows = 5

    private var isReady: Bool { permissions.isAccessibilityGranted }
    private var isOn: Bool { ruleStore.isEngineEnabled && isReady }
    private var activeCount: Int { ruleStore.rules.reduce(0) { $0 + ($1.isEnabled ? 1 : 0) } }

    private var displayedRules: [MappingRule] {
        let sorted = ruleStore.rules.sorted { lhs, rhs in
            if lhs.isEnabled != rhs.isEnabled { return lhs.isEnabled }
            return lhs.createdAt < rhs.createdAt
        }
        return Array(sorted.prefix(Self.maxRows))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if !isReady { permissionBanner }

            masterCard

            rulesSection

            footer
        }
        .padding(14)
        .frame(width: 310)
        .onChange(of: ruleStore.rules.count) { _, _ in onLayoutChanged() }
        .onChange(of: isReady) { _, _ in onLayoutChanged() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("KeyRemapper").font(PanelStyle.title(13))
            Spacer()
            statusChip
        }
    }

    private var statusChip: some View {
        let (label, color): (String, Color) = !isReady
            ? ("Needs Access", .orange)
            : (isOn ? ("Active", .green) : ("Paused", Color.secondary))
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(PanelStyle.caption(10.5)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.07)))
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility is off").font(PanelStyle.body(11.5))
                Text("Shortcuts need it to work.").font(PanelStyle.caption(10.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Allow") {
                onDismiss()
                permissions.requestAccessibilityPermission()
            }
            .buttonStyle(PanelPillButtonStyle())
        }
        .padding(10)
        .panelCard()
    }

    // MARK: - Master switch

    private var masterCard: some View {
        HStack(spacing: 10) {
            Image(systemName: isOn ? "command" : "pause.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? Color.primary : Color.primary.opacity(0.45))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(isOn ? 0.12 : 0.06)))

            VStack(alignment: .leading, spacing: 1) {
                Text("All Shortcuts").font(PanelStyle.body(12.5))
                Text(ruleStore.rules.isEmpty
                     ? "None set up yet"
                     : "\(activeCount) of \(ruleStore.rules.count) enabled")
                    .font(PanelStyle.caption(10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 6)

            PanelPillSwitch(isOn: ruleStore.isEngineEnabled) {
                withAnimation(.snappy(duration: 0.2)) {
                    env.setEngineEnabled(!ruleStore.isEngineEnabled)
                }
            }
            .disabled(!isReady)
            .opacity(isReady ? 1 : 0.4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .panelCard()
    }

    // MARK: - Rules

    @ViewBuilder
    private var rulesSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Shortcuts")
                    .font(PanelStyle.caption(11))
                    .foregroundStyle(.secondary)
                Spacer()
                if ruleStore.rules.count > Self.maxRows {
                    Button("See All (\(ruleStore.rules.count))", action: onOpenSettings)
                        .buttonStyle(.plain)
                        .font(PanelStyle.caption(10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)

            if displayedRules.isEmpty {
                Button(action: onOpenSettings) {
                    HStack(spacing: 10) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Add your first shortcut").font(PanelStyle.body(12))
                            Text("Remap a key, a mouse button or launch an app")
                                .font(PanelStyle.caption(10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .panelCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(displayedRules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 {
                            Rectangle()
                                .fill(Color.primary.opacity(0.07))
                                .frame(height: 0.75)
                                .padding(.leading, 48)
                        }
                        PanelShortcutRow(
                            rule: rule,
                            onToggle: {
                                withAnimation(.snappy(duration: 0.18)) { ruleStore.toggleRule(id: rule.id) }
                            },
                            onRunQuickAction: { env.actionExecutor.executeQuickAction(for: rule) }
                        )
                    }
                }
                .panelCard()
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Text("⌃⌥⌘⎋ pauses everything")
                .font(PanelStyle.caption(10))
                .foregroundStyle(.tertiary)

            Spacer()

            Button(action: onOpenSettings) {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(PanelIconButtonStyle())
            .help("Open KeyRemapper")

            Menu {
                Button("Open KeyRemapper…", action: onOpenSettings)
                Button(ruleStore.isEngineEnabled ? "Pause All Shortcuts" : "Resume Shortcuts") {
                    env.setEngineEnabled(!ruleStore.isEngineEnabled)
                }
                if !isReady {
                    Button("Allow Accessibility Access…") {
                        onDismiss()
                        permissions.requestAccessibilityPermission()
                    }
                }
                Divider()
                Toggle("Open at Login", isOn: Binding(
                    get: { env.loginItem.isEnabled },
                    set: { env.loginItem.setEnabled($0) }
                ))
                Divider()
                Button("Quit KeyRemapper") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 2)
    }
}

private struct PanelShortcutRow: View {
    let rule: MappingRule
    let onToggle: () -> Void
    let onRunQuickAction: () -> Void

    @State private var isHovered = false

    private var titleText: String {
        let trimmed = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !trimmed.contains("→") { return trimmed }
        return rule.action.conciseTargetDisplay.text
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: rule.action.category.systemImage)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(rule.isEnabled ? 0.9 : 0.4))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(rule.isEnabled ? 0.10 : 0.05)))

            VStack(alignment: .leading, spacing: 1) {
                Text(titleText)
                    .font(PanelStyle.body(12))
                    .foregroundStyle(Color.primary.opacity(rule.isEnabled ? 0.95 : 0.5))
                    .lineLimit(1)
                Text(rule.trigger.displayString)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            if rule.action.category.isQuickAction && rule.isEnabled && isHovered {
                Button(action: onRunQuickAction) {
                    Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                }
                .buttonStyle(PanelIconButtonStyle(size: 22))
                .help("Run now")
                .transition(.opacity)
            }

            PanelPillSwitch(isOn: rule.isEnabled, action: onToggle)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.05 : 0))
                .padding(.horizontal, 3)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovered = hovering }
        }
    }
}
