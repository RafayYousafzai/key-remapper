import SwiftUI
import AppKit
import KeyRemapperCore

struct InputRecorderButton: View {
    @Binding var trigger: InputTrigger
    let engine: EventTapEngine
    var allowMouseAndScroll: Bool = true
    var prompt: String = "Record"

    @State private var isRecording = false
    @State private var showManualPicker = false
    @State private var localMonitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button {
                isRecording ? stopRecording() : startRecording()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(.white.opacity(isRecording ? 0.22 : 0.10))
                            .frame(width: 28, height: 28)

                        Image(systemName: isRecording ? "waveform" : iconForTrigger(trigger.input))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(isRecording ? 0.98 : 0.78))
                            .symbolEffect(.pulse, isActive: isRecording)
                    }

                    if isRecording {
                        Text(allowMouseAndScroll
                             ? "Press any key, mouse button, or scroll…"
                             : "Press any key or shortcut…")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                    } else {
                        Text(trigger.displayString)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.95))
                    }

                    Spacer(minLength: 8)

                    Text(isRecording ? "Cancel" : prompt)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(isRecording ? 0.90 : 0.50))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(.white.opacity(isRecording ? 0.16 : 0.08), in: Capsule())
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frostedGlassCard(
                    cornerRadius: 14,
                    fillOpacity: isRecording ? 0.13 : 0.07,
                    strokeOpacity: isRecording ? 0.38 : 0.11
                )
            }
            .buttonStyle(.plain)

            Button {
                stopRecording()
                showManualPicker.toggle()
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 38, height: 44)
                    .frostedGlassCard(cornerRadius: 14, fillOpacity: 0.07, strokeOpacity: 0.11)
            }
            .buttonStyle(.plain)
            .help("Choose from list")
            .popover(isPresented: $showManualPicker, arrowEdge: .bottom) {
                ManualInputPickerPopover(
                    trigger: $trigger,
                    allowMouseAndScroll: allowMouseAndScroll
                )
            }
        }
        .onDisappear(perform: stopRecording)
    }

    private func iconForTrigger(_ input: TriggerInput) -> String {
        switch input {
        case .key: return "command"
        case .mouseButton: return "computermouse.fill"
        case .scrollWheel: return "arrow.up.and.down"
        }
    }

    private func startRecording() {
        isRecording = true

        if engine.isTapActive {
            engine.startCapturingInput { captured in
                Task { @MainActor in
                    if !allowMouseAndScroll {
                        guard case .key = captured.input else { return }
                    }
                    self.trigger = captured
                    self.stopRecording()
                }
            }
        } else {
            let mask: NSEvent.EventTypeMask = allowMouseAndScroll
                ? [.keyDown, .flagsChanged, .rightMouseDown, .otherMouseDown, .scrollWheel]
                : [.keyDown, .flagsChanged]

            localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { event in
                if let captured = Self.captureFromNSEvent(event, allowMouseAndScroll: allowMouseAndScroll) {
                    self.trigger = captured
                    self.stopRecording()
                    return nil
                }
                return event
            }
        }
    }

    private func stopRecording() {
        isRecording = false
        engine.cancelCapturingInput()
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    private static func captureFromNSEvent(_ event: NSEvent, allowMouseAndScroll: Bool) -> InputTrigger? {
        var mods: ModifierMask = []
        if event.modifierFlags.contains(.control) { mods.insert(.control) }
        if event.modifierFlags.contains(.option) { mods.insert(.option) }
        if event.modifierFlags.contains(.shift) { mods.insert(.shift) }
        if event.modifierFlags.contains(.command) { mods.insert(.command) }

        switch event.type {
        case .keyDown:
            return InputTrigger(input: .key(keyCode: event.keyCode), modifiers: mods)
        case .flagsChanged:
            return InputTrigger(input: .key(keyCode: event.keyCode), modifiers: mods)
        case .rightMouseDown where allowMouseAndScroll:
            return InputTrigger(input: .mouseButton(buttonNumber: 1), modifiers: mods)
        case .otherMouseDown where allowMouseAndScroll:
            return InputTrigger(input: .mouseButton(buttonNumber: Int32(event.buttonNumber)), modifiers: mods)
        case .scrollWheel where allowMouseAndScroll:
            let dy = event.scrollingDeltaY
            let dx = event.scrollingDeltaX
            guard dy != 0 || dx != 0 else { return nil }
            let dir: ScrollDirection = abs(dy) >= abs(dx) ? (dy > 0 ? .up : .down) : (dx > 0 ? .left : .right)
            return InputTrigger(input: .scrollWheel(direction: dir), modifiers: mods)
        default:
            return nil
        }
    }
}

private struct ManualInputPickerPopover: View {
    @Binding var trigger: InputTrigger
    let allowMouseAndScroll: Bool

    @State private var inputKind: Int = 0
    @State private var searchText: String = ""

    private var filteredKeys: [KeyCodeCatalog.KeyInfo] {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return KeyCodeCatalog.allKeys
        }
        return KeyCodeCatalog.allKeys.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) ||
            $0.category.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if allowMouseAndScroll {
                Picker("", selection: $inputKind) {
                    Text("Key").tag(0)
                    Text("Mouse").tag(1)
                    Text("Scroll").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            HStack(spacing: 6) {
                Text("Modifiers")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                modifierChip("⌃", flag: .control)
                modifierChip("⌥", flag: .option)
                modifierChip("⇧", flag: .shift)
                modifierChip("⌘", flag: .command)
            }

            Divider()

            if inputKind == 0 || !allowMouseAndScroll {
                TextField("Filter keys…", text: $searchText)
                    .textFieldStyle(.roundedBorder)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredKeys, id: \.code) { info in
                            Button {
                                trigger = InputTrigger(input: .key(keyCode: info.code), modifiers: trigger.modifiers)
                            } label: {
                                HStack {
                                    Text(info.name)
                                        .font(.callout.weight(.medium))
                                    Spacer()
                                    Text(info.category)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(
                                isSelectedKey(info.code) ? Color.white.opacity(0.14) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                    }
                }
                .frame(height: 210)
            } else if inputKind == 1 {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(KeyCodeCatalog.commonMouseButtons, id: \.number) { item in
                        Button {
                            trigger = InputTrigger(input: .mouseButton(buttonNumber: item.number), modifiers: trigger.modifiers)
                        } label: {
                            HStack {
                                Text(item.name)
                                Spacer()
                                if case .mouseButton(let b) = trigger.input, b == item.number {
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(ScrollDirection.allCases, id: \.self) { dir in
                        Button {
                            trigger = InputTrigger(input: .scrollWheel(direction: dir), modifiers: trigger.modifiers)
                        } label: {
                            HStack {
                                Text(dir.symbol)
                                Spacer()
                                if case .scrollWheel(let d) = trigger.input, d == dir {
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
        .environment(\.colorScheme, .dark)
        .onAppear {
            switch trigger.input {
            case .key: inputKind = 0
            case .mouseButton: inputKind = 1
            case .scrollWheel: inputKind = 2
            }
        }
    }

    private func isSelectedKey(_ code: UInt16) -> Bool {
        if case .key(let c) = trigger.input { return c == code }
        return false
    }

    private func modifierChip(_ symbol: String, flag: ModifierMask) -> some View {
        let isOn = trigger.modifiers.contains(flag)
        return Button {
            var mods = trigger.modifiers
            if isOn { mods.remove(flag) } else { mods.insert(flag) }
            trigger = InputTrigger(input: trigger.input, modifiers: mods)
        } label: {
            Text(symbol)
                .font(.callout.weight(.semibold))
                .frame(width: 30, height: 26)
                .background(
                    isOn ? Color.white.opacity(0.90) : Color.white.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .foregroundStyle(isOn ? Color(white: 0.10) : .white)
        }
        .buttonStyle(.plain)
    }
}
