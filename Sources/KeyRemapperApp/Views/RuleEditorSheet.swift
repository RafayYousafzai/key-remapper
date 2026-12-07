import SwiftUI
import AppKit
import UniformTypeIdentifiers
import KeyRemapperCore

private enum FlatActionKind: String, CaseIterable, Identifiable {
    case key = "Key"
    case mouse = "Mouse"
    case app = "App"
    case link = "Link"
    case text = "Text"
    case script = "Script"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .key: return "command"
        case .mouse: return "computermouse.fill"
        case .app: return "app.fill"
        case .link: return "safari"
        case .text: return "text.cursor"
        case .script: return "terminal"
        }
    }
}

struct RuleEditorSheet: View {
    let existingRule: MappingRule?
    let engine: EventTapEngine
    let onSave: (MappingRule) -> Void

    @Environment(\.dismiss) private var dismiss

    // Core Rule State
    @State private var name: String = ""
    @State private var isEnabled: Bool = true
    @State private var trigger: InputTrigger = InputTrigger(input: .key(keyCode: 111))
    @State private var passThroughOriginal: Bool = false
    @State private var confirmedLeftClickOverride: Bool = false
    @State private var showOptionsPopover: Bool = false

    // Single-level action selector (zero nested modes!)
    @State private var kind: FlatActionKind = .key
    @State private var useKeySequence: Bool = false

    // Action Payloads
    @State private var targetKeyTrigger: InputTrigger = InputTrigger(input: .key(keyCode: 53))
    @State private var targetMouseButton: Int32 = 1
    @State private var targetMouseModifiers: ModifierMask = []
    @State private var appPath: String = "/System/Applications/Calculator.app"
    @State private var appName: String = "Calculator"
    @State private var urlOrFileTarget: String = "https://apple.com"
    @State private var snippetText: String = ""
    @State private var macroSteps: [MacroStep] = []
    @State private var nextMacroTrigger: InputTrigger = InputTrigger(input: .key(keyCode: 8), modifiers: [.command])
    @State private var shellCommand: String = ""
    @State private var shellTestOutput: String?
    @State private var isTestingShell: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Clean Header: Live Preview Equation
            let preview = buildAction().conciseTargetDisplay
            HStack(spacing: 10) {
                MinimalKeycap(
                    text: trigger.displayString,
                    icon: trigger.input.subtleIconName
                )
                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.35))
                MinimalKeycap(
                    text: preview.text,
                    icon: preview.icon,
                    appIconPath: preview.appPath,
                    prominent: true
                )
                Spacer()
                MinimalPillSwitch(isOn: isEnabled, width: 36, height: 20) {
                    isEnabled.toggle()
                }
            }

            Divider().overlay(.white.opacity(0.08))

            // 1. Trigger
            VStack(alignment: .leading, spacing: 8) {
                Text("When pressed")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))

                InputRecorderButton(
                    trigger: $trigger,
                    engine: engine,
                    allowMouseAndScroll: true,
                    prompt: "Record"
                )

                if trigger.isUnmodifiedLeftClick {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                        Toggle("Allow remapping plain Left Click (⌃⌥⌘⎋ pauses anytime)", isOn: $confirmedLeftClickOverride)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.80))
                    }
                    .padding(10)
                    .frostedGlassCard(cornerRadius: 12, fillOpacity: 0.08, strokeOpacity: 0.15)
                }
            }

            // 2. Single-Row Monochrome Action Selector + Focused Input
            VStack(alignment: .leading, spacing: 12) {
                Text("Do this")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))

                // Flat 6-pill bar (no nested dropdowns or loud rainbow boxes)
                HStack(spacing: 6) {
                    ForEach(FlatActionKind.allCases) { item in
                        let selected = kind == item
                        Button {
                            withAnimation(.snappy(duration: 0.16)) {
                                kind = item
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(item.rawValue)
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(selected ? Color(white: 0.10) : .white.opacity(0.75))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? .white.opacity(0.92) : .white.opacity(0.07))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Focused configuration area
                actionInputArea
            }

            Spacer(minLength: 4)

            // Footer
            HStack {
                if trigger.isPanicShortcut {
                    Text("⌃⌥⌘⎋ is reserved for pause")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                } else {
                    Button {
                        showOptionsPopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3")
                            Text("Options")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.50))
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showOptionsPopover, arrowEdge: .top) {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("Optional note", text: $name)
                                .textFieldStyle(.roundedBorder)
                            Toggle("Keep original key/click active too", isOn: $passThroughOriginal)
                                .font(.system(size: 12.5))
                        }
                        .padding(14)
                        .frame(width: 260)
                        .environment(\.colorScheme, .dark)
                    }
                }

                Spacer()

                Button("Cancel") {
                    engine.cancelCapturingInput()
                    dismiss()
                }
                .buttonStyle(GlassPillButtonStyle(prominent: false))
                .keyboardShortcut(.cancelAction)

                Button(existingRule == nil ? "Add" : "Save") {
                    save()
                }
                .buttonStyle(GlassPillButtonStyle(prominent: true))
                .disabled(!canSave)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(red: 0.12, green: 0.14, blue: 0.18))
        .environment(\.colorScheme, .dark)
        .onAppear(perform: populateFromExisting)
    }

    // MARK: - Focused Action Inputs

    @ViewBuilder
    private var actionInputArea: some View {
        switch kind {
        case .key:
            InputRecorderButton(
                trigger: $targetKeyTrigger,
                engine: engine,
                allowMouseAndScroll: false,
                prompt: "Record"
            )

        case .mouse:
            HStack(spacing: 10) {
                Picker("", selection: $targetMouseButton) {
                    ForEach(KeyCodeCatalog.commonMouseButtons, id: \.number) { btn in
                        Text(btn.name).tag(btn.number)
                    }
                }
                .labelsHidden()

                Spacer()

                HStack(spacing: 5) {
                    mouseModChip("⌃", flag: .control)
                    mouseModChip("⌥", flag: .option)
                    mouseModChip("⇧", flag: .shift)
                    mouseModChip("⌘", flag: .command)
                }
            }
            .padding(12)
            .frostedGlassCard(cornerRadius: 14, fillOpacity: 0.07, strokeOpacity: 0.11)

        case .app:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    if FileManager.default.fileExists(atPath: appPath) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: appPath))
                            .resizable()
                            .frame(width: 30, height: 30)
                    } else {
                        Image(systemName: "app.fill")
                            .font(.title3)
                            .foregroundStyle(.white.opacity(0.6))
                    }

                    Text(appName.isEmpty ? "Select App" : appName)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.white)

                    Spacer()

                    Button("Choose…") {
                        chooseApplication()
                    }
                    .buttonStyle(GlassPillButtonStyle(prominent: false))
                }
                .padding(12)
                .frostedGlassCard(cornerRadius: 14, fillOpacity: 0.07, strokeOpacity: 0.11)

                let runningApps = NSWorkspace.shared.runningApplications
                    .filter { $0.activationPolicy == .regular && $0.bundleURL != nil }
                if !runningApps.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(runningApps, id: \.processIdentifier) { app in
                                if let url = app.bundleURL {
                                    Button {
                                        appPath = url.path
                                        appName = app.localizedName ?? url.deletingPathExtension().lastPathComponent
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                                .resizable()
                                                .frame(width: 14, height: 14)
                                            Text(app.localizedName ?? url.lastPathComponent)
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(.white.opacity(0.80))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .frostedGlassCard(cornerRadius: 99, fillOpacity: 0.07, strokeOpacity: 0.10)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

        case .link:
            HStack(spacing: 8) {
                TextField("https://apple.com or ~/Downloads", text: $urlOrFileTarget)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frostedGlassCard(cornerRadius: 12, fillOpacity: 0.07, strokeOpacity: 0.11)

                Button("Browse…") {
                    chooseFileOrFolder()
                }
                .buttonStyle(GlassPillButtonStyle(prominent: false))
            }

        case .text:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    subTabPill("Text Snippet", selected: !useKeySequence) { useKeySequence = false }
                    subTabPill("Key Sequence", selected: useKeySequence) { useKeySequence = true }
                }

                if !useKeySequence {
                    TextEditor(text: $snippetText)
                        .font(.system(size: 13.5))
                        .scrollContentBackground(.hidden)
                        .frame(height: 82)
                        .padding(8)
                        .frostedGlassCard(cornerRadius: 12, fillOpacity: 0.07, strokeOpacity: 0.11)
                } else {
                    HStack(spacing: 8) {
                        InputRecorderButton(
                            trigger: $nextMacroTrigger,
                            engine: engine,
                            allowMouseAndScroll: false,
                            prompt: "Key"
                        )
                        Button("Add") {
                            if case .key(let code) = nextMacroTrigger.input {
                                macroSteps.append(MacroStep(
                                    keyCode: code,
                                    modifiers: nextMacroTrigger.modifiers,
                                    delayAfterMs: 35
                                ))
                            }
                        }
                        .buttonStyle(GlassPillButtonStyle(prominent: false))
                    }

                    if !macroSteps.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(macroSteps) { step in
                                    HStack(spacing: 5) {
                                        Text(step.displayString)
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        Button {
                                            macroSteps.removeAll { $0.id == step.id }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.white.opacity(0.5))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .frostedGlassCard(cornerRadius: 99, fillOpacity: 0.09, strokeOpacity: 0.12)
                                }
                            }
                        }
                    }
                }
            }

        case .script:
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $shellCommand)
                    .font(.system(size: 12.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(height: 76)
                    .padding(8)
                    .frostedGlassCard(cornerRadius: 12, fillOpacity: 0.07, strokeOpacity: 0.11)

                HStack {
                    if let output = shellTestOutput {
                        Text(output)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    } else {
                        Text("Runs via zsh")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.38))
                    }
                    Spacer()
                    Button(isTestingShell ? "Running…" : "Test") {
                        testShellCommand()
                    }
                    .buttonStyle(GlassPillButtonStyle(prominent: false))
                    .disabled(isTestingShell || shellCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func subTabPill(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(selected ? 0.95 : 0.48))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(.white.opacity(selected ? 0.13 : 0.0), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func mouseModChip(_ symbol: String, flag: ModifierMask) -> some View {
        let isOn = targetMouseModifiers.contains(flag)
        return Button {
            if isOn { targetMouseModifiers.remove(flag) } else { targetMouseModifiers.insert(flag) }
        } label: {
            Text(symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 28, height: 26)
                .background(isOn ? Color.white.opacity(0.90) : Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(isOn ? Color(white: 0.10) : .white)
        }
        .buttonStyle(.plain)
    }

    private var canSave: Bool {
        if trigger.isPanicShortcut { return false }
        if trigger.isUnmodifiedLeftClick && !confirmedLeftClickOverride { return false }

        switch kind {
        case .key:
            if case .key = targetKeyTrigger.input { return true }
            return false
        case .mouse:
            return true
        case .app:
            return !appPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .link:
            return ActionExecutor.resolveURLOrFile(urlOrFileTarget) != nil
        case .text:
            return useKeySequence ? !macroSteps.isEmpty : !snippetText.isEmpty
        case .script:
            return !shellCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func buildAction() -> MappingAction {
        switch kind {
        case .key:
            let code: UInt16
            if case .key(let c) = targetKeyTrigger.input { code = c } else { code = 53 }
            return .remapKey(keyCode: code, modifiers: targetKeyTrigger.modifiers)
        case .mouse:
            return .remapMouseButton(buttonNumber: targetMouseButton, modifiers: targetMouseModifiers)
        case .app:
            return .launchApp(appPath: appPath, appName: appName)
        case .link:
            return .openURLOrFile(target: urlOrFileTarget.trimmingCharacters(in: .whitespacesAndNewlines))
        case .text:
            return useKeySequence ? .keyMacro(steps: macroSteps) : .typeText(text: snippetText)
        case .script:
            return .runShellCommand(command: shellCommand)
        }
    }

    private func save() {
        engine.cancelCapturingInput()
        let cleanedName = name.contains("→") ? "" : name.trimmingCharacters(in: .whitespacesAndNewlines)
        let rule = MappingRule(
            id: existingRule?.id ?? UUID(),
            name: cleanedName,
            isEnabled: isEnabled,
            trigger: trigger,
            action: buildAction(),
            passThroughOriginal: passThroughOriginal,
            createdAt: existingRule?.createdAt ?? Date()
        )
        onSave(rule)
        dismiss()
    }

    private func populateFromExisting() {
        guard let rule = existingRule else { return }
        // Strip old verbose "A → B" starter rule strings automatically
        name = rule.name.contains("→") ? "" : rule.name
        isEnabled = rule.isEnabled
        trigger = rule.trigger
        passThroughOriginal = rule.passThroughOriginal
        if rule.trigger.isUnmodifiedLeftClick {
            confirmedLeftClickOverride = true
        }

        switch rule.action {
        case .remapKey(let keyCode, let modifiers):
            kind = .key
            targetKeyTrigger = InputTrigger(input: .key(keyCode: keyCode), modifiers: modifiers)
        case .remapMouseButton(let buttonNumber, let modifiers):
            kind = .mouse
            targetMouseButton = buttonNumber
            targetMouseModifiers = modifiers
        case .launchApp(let path, let label):
            kind = .app
            appPath = path
            appName = label
        case .openURLOrFile(let target):
            kind = .link
            urlOrFileTarget = target
        case .typeText(let text):
            kind = .text
            useKeySequence = false
            snippetText = text
        case .keyMacro(let steps):
            kind = .text
            useKeySequence = true
            macroSteps = steps
        case .runShellCommand(let cmd):
            kind = .script
            shellCommand = cmd
        }
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose Application"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            appPath = url.path
            appName = url.deletingPathExtension().lastPathComponent
        }
    }

    private func chooseFileOrFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose File or Folder"
        panel.allowsMultipleSelection = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            urlOrFileTarget = url.path
        }
    }

    private func testShellCommand() {
        let cmd = shellCommand
        isTestingShell = true
        Task {
            let result = await ActionExecutor.runShellCommand(cmd, timeoutSeconds: 10)
            await MainActor.run {
                let body = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                shellTestOutput = body.isEmpty ? "Done (exit \(result.exitCode))" : body
                isTestingShell = false
            }
        }
    }
}
