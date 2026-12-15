import SwiftUI
import AppKit
import UniformTypeIdentifiers
import KeyRemapperCore

private enum ViewTab: String, CaseIterable, Identifiable {
    case all = "All"
    case remaps = "Remaps"
    case actions = "Quick Actions"
    case activity = "Activity"

    var id: String { rawValue }
}

/// Configures the hosting NSWindow so the titlebar seamlessly blends into our frosted glass canvas.
private struct TransparentWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isOpaque = false
            window.backgroundColor = .clear
            window.isMovableByWindowBackground = true
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct MainWindowView: View {
    @ObservedObject var env: AppEnvironment

    @State private var selectedTab: ViewTab = .all
    @State private var searchText: String = ""
    @State private var isSearching: Bool = false
    @State private var showingNewRuleSheet = false
    @State private var editingRule: MappingRule?
    @State private var toastMessage: String?

    private var activeCount: Int {
        env.ruleStore.rules.filter(\.isEnabled).count
    }

    private var filteredRules: [MappingRule] {
        env.ruleStore.rules.filter { rule in
            switch selectedTab {
            case .all, .activity:
                break
            case .remaps:
                guard !rule.action.category.isQuickAction else { return false }
            case .actions:
                guard rule.action.category.isQuickAction else { return false }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return true }
            return rule.trigger.displayString.localizedCaseInsensitiveContains(q)
                || rule.action.summary.localizedCaseInsensitiveContains(q)
                || rule.name.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Frosted Behind-Window Glass Backdrop (identical palette to our Sound-style top panel)
            BehindWindowBlurView(material: .hudWindow, cornerRadius: 0)
                .ignoresSafeArea()
            Color.black.opacity(0.38)
                .ignoresSafeArea()
            TransparentWindowConfigurator()
                .frame(width: 0, height: 0)

            VStack(alignment: .leading, spacing: 16) {
                // 1. Top Control Card (mirrors the Sound panel header card)
                topHeaderCard

                // 2. Permission Setup Card (only shown if Accessibility is missing)
                if !env.permissionManager.isAccessibilityGranted {
                    permissionBannerCard
                }

                // 3. Minimal Tab & Search Row
                filterBar

                // 4. Main Content Card
                if selectedTab == .activity {
                    activityCard
                } else {
                    shortcutsCard
                }

                // 5. Quiet Footer (mirrors the Sound panel bottom bar)
                footerBar
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 16)

            if let toast = toastMessage {
                Text(toast)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .frostedGlassCard(cornerRadius: 99, fillOpacity: 0.18, strokeOpacity: 0.22)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(minWidth: 600, idealWidth: 650, minHeight: 480, idealHeight: 540)
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $showingNewRuleSheet) {
            RuleEditorSheet(existingRule: nil, engine: env.engine) { newRule in
                env.ruleStore.addRule(newRule)
            }
        }
        .sheet(item: $editingRule) { ruleToEdit in
            RuleEditorSheet(existingRule: ruleToEdit, engine: env.engine) { updated in
                env.ruleStore.updateRule(updated)
            }
        }
        .alert("Shortcuts Paused", isPresented: $env.panicAlertTriggered) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("⌃⌥⌘⎋ was pressed. Flip the switch at the top right back on whenever you're ready.")
        }
    }

    // MARK: - 1. Top Control Card

    private var topHeaderCard: some View {
        let isReady = env.permissionManager.isAccessibilityGranted
        let isOn = env.ruleStore.isEngineEnabled && isReady

        return HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.white.opacity(isOn ? 0.18 : 0.08))
                    .frame(width: 38, height: 38)
                Image(systemName: isOn ? "command" : "pause.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(isOn ? 0.95 : 0.50))
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("KeyRemapper")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)

                Text(statusText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.50))
            }

            Spacer()

            Button {
                showingNewRuleSheet = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    Text("New")
                }
            }
            .buttonStyle(GlassPillButtonStyle(prominent: true))

            MinimalPillSwitch(isOn: env.ruleStore.isEngineEnabled, width: 42, height: 23) {
                env.setEngineEnabled(!env.ruleStore.isEngineEnabled)
            }
        }
        .padding(16)
        .frostedGlassCard(cornerRadius: 20, fillOpacity: 0.075, strokeOpacity: 0.12)
    }

    private var statusText: String {
        if !env.permissionManager.isAccessibilityGranted {
            return "Accessibility permission required"
        }
        if !env.ruleStore.isEngineEnabled {
            return "Paused"
        }
        if activeCount == 0 {
            return "Standby • Turn on a shortcut below"
        }
        return "\(activeCount) active shortcut\(activeCount == 1 ? "" : "s")"
    }

    // MARK: - 2. Permission Card

    private var permissionBannerCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 32, height: 32)
                .background(.orange.opacity(0.16), in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text("Allow Accessibility Access")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Required so macOS lets KeyRemapper remap keys and mouse buttons.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
            }

            Spacer()

            Button("Reset") {
                env.permissionManager.resetAndRequestAccessibilityPermission {
                    env.engine.stop()
                }
            }
            .buttonStyle(GlassPillButtonStyle(prominent: false))
            .help("Use if the toggle in System Settings already appears On")

            Button("Allow") {
                env.permissionManager.requestAccessibilityPermission()
            }
            .buttonStyle(GlassPillButtonStyle(prominent: true))
        }
        .padding(14)
        .frostedGlassCard(cornerRadius: 18, fillOpacity: 0.08, strokeOpacity: 0.14)
    }

    // MARK: - 3. Minimal Filter & Search Bar

    private var filterBar: some View {
        HStack(spacing: 6) {
            ForEach(ViewTab.allCases) { tab in
                let selected = selectedTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.18)) {
                        selectedTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(.white.opacity(selected ? 0.95 : 0.48))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule(style: .continuous)
                                .fill(.white.opacity(selected ? 0.12 : 0.0))
                        )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if isSearching {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                    TextField("Filter…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .frame(width: 130)
                    Button {
                        searchText = ""
                        withAnimation(.snappy(duration: 0.16)) {
                            isSearching = false
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .frostedGlassCard(cornerRadius: 99, fillOpacity: 0.07, strokeOpacity: 0.10)
            } else {
                Button {
                    withAnimation(.snappy(duration: 0.16)) {
                        isSearching = true
                    }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: - 4. Shortcuts Glass Card

    private var shortcutsCard: some View {
        ScrollView {
            if filteredRules.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "command")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(.white.opacity(0.30))
                    Text(searchText.isEmpty ? "No shortcuts yet" : "No matching shortcuts")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.50))
                    if searchText.isEmpty {
                        Button("Create Shortcut") {
                            showingNewRuleSheet = true
                        }
                        .buttonStyle(GlassPillButtonStyle(prominent: false))
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
            } else {
                VStack(spacing: 2) {
                    ForEach(filteredRules) { rule in
                        MinimalShortcutRow(
                            rule: rule,
                            hasConflict: env.ruleStore.conflictingRuleIDs.contains(rule.id),
                            onToggle: { env.ruleStore.toggleRule(id: rule.id) },
                            onEdit: { editingRule = rule },
                            onRunQuickAction: {
                                env.actionExecutor.executeQuickAction(for: rule)
                                showToast("Ran \(rule.action.conciseTargetDisplay.text)")
                            },
                            onDelete: {
                                env.ruleStore.deleteRules(ids: [rule.id])
                            }
                        )
                    }
                }
                .padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frostedGlassCard(cornerRadius: 20, fillOpacity: 0.055, strokeOpacity: 0.09)
    }

    // MARK: - Activity Card

    private var activityCard: some View {
        ActivityLogCard(logger: env.activityLogger)
    }

    // MARK: - 5. Footer Bar (mirrors Sound panel's hint + ⚙️ ⌄ menu)

    private var footerBar: some View {
        HStack {
            Text("Click any row to edit  •  ⌃⌥⌘⎋ pauses all shortcuts")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.36))

            Spacer()

            Menu {
                Button {
                    importRules()
                } label: {
                    Label("Import Shortcuts…", systemImage: "square.and.arrow.down")
                }

                Button {
                    exportRules()
                } label: {
                    Label("Export Shortcuts…", systemImage: "square.and.arrow.up")
                }

                Divider()

                Toggle(isOn: Binding(
                    get: { env.loginItem.isEnabled },
                    set: { env.loginItem.setEnabled($0) }
                )) {
                    Label("Open at Login", systemImage: "power.circle")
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
                        .font(.system(size: 13.5, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 4)
    }

    private func showToast(_ text: String) {
        withAnimation(.snappy(duration: 0.2)) {
            toastMessage = text
        }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.2)) {
                    if toastMessage == text { toastMessage = nil }
                }
            }
        }
    }

    private func exportRules() {
        guard let data = try? env.ruleStore.exportJSONData() else { return }
        let panel = NSSavePanel()
        panel.title = "Export Shortcuts"
        panel.nameFieldStringValue = "KeyRemapper-Shortcuts.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
            showToast("Exported shortcuts")
        }
    }

    private func importRules() {
        let panel = NSOpenPanel()
        panel.title = "Import Shortcuts"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? Data(contentsOf: url),
           (try? env.ruleStore.importJSONData(data, replaceExisting: false)) != nil {
            showToast("Imported shortcuts")
        }
    }
}

// MARK: - Self-Explanatory Minimal Shortcut Row (`[Trigger] → [Action]`)

private struct MinimalShortcutRow: View {
    let rule: MappingRule
    let hasConflict: Bool
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onRunQuickAction: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    /// Only show a custom note if the user explicitly typed a label that isn't an old `"A → B"` starter description.
    private var optionalCustomNote: String? {
        let trimmed = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("→") else { return nil }
        return trimmed
    }

    var body: some View {
        let target = rule.action.conciseTargetDisplay

        HStack(spacing: 12) {
            // 1. Trigger Keycap
            MinimalKeycap(
                text: rule.trigger.displayString,
                icon: rule.trigger.input.subtleIconName
            )

            // 2. Clean Arrow
            Image(systemName: "arrow.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white.opacity(0.30))

            // 3. Target Keycap / Action Pill
            MinimalKeycap(
                text: target.text,
                icon: target.icon,
                appIconPath: target.appPath,
                prominent: true
            )

            if let note = optionalCustomNote {
                Text(note)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }

            if hasConflict {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .help("Duplicate trigger")
            }

            Spacer(minLength: 8)

            // Hover-only subtle actions (zero permanent button clutter)
            if isHovered {
                HStack(spacing: 6) {
                    if rule.action.category.isQuickAction {
                        Button(action: onRunQuickAction) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white.opacity(0.80))
                                .frame(width: 26, height: 26)
                                .background(.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Test Quick Action")
                    }

                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .frame(width: 26, height: 26)
                            .background(.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Delete")
                }
                .transition(.opacity)
            }

            // 4. Sleek Monochrome Pill Switch
            MinimalPillSwitch(isOn: rule.isEnabled, width: 36, height: 20, action: onToggle)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .opacity(rule.isEnabled ? 1.0 : 0.52)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(isHovered ? 0.065 : 0.0))
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture(perform: onEdit)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .contextMenu {
            Button("Edit…", action: onEdit)
            if rule.action.category.isQuickAction {
                Button("Run Now", action: onRunQuickAction)
            }
            Button(rule.isEnabled ? "Turn Off" : "Turn On", action: onToggle)
            Divider()
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

/// Observes only the logger, so new log entries redraw this list and nothing else.
private struct ActivityLogCard: View {
    @ObservedObject var logger: ActivityLogger

    var body: some View {
        ScrollView {
            if logger.entries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.30))
                    Text("No recent activity")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 56)
            } else {
                VStack(spacing: 4) {
                    HStack {
                        Spacer()
                        Button("Clear") {
                            logger.clear()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .buttonStyle(.plain)
                        .padding(.trailing, 8)
                        .padding(.top, 4)
                    }

                    ForEach(logger.entries) { entry in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(entry.isError ? Color.red : Color.white.opacity(0.55))
                                .frame(width: 6, height: 6)
                                .padding(.top, 6)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(entry.triggerDisplay)
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.white.opacity(0.92))
                                    Text("→")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.white.opacity(0.35))
                                    Text(entry.actionSummary)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.white.opacity(0.75))
                                    Spacer()
                                    Text(entry.timestamp, style: .time)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.35))
                                }

                                if let detail = entry.detailOutput, !detail.isEmpty {
                                    Text(detail)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(entry.isError ? .red : .white.opacity(0.48))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                }
                .padding(8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frostedGlassCard(cornerRadius: 20, fillOpacity: 0.055, strokeOpacity: 0.09)
    }
}
