import Foundation

public struct MacroStep: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var keyCode: UInt16
    public var modifiers: ModifierMask
    public var delayAfterMs: Int

    public init(
        id: UUID = UUID(),
        keyCode: UInt16,
        modifiers: ModifierMask = [],
        delayAfterMs: Int = 35
    ) {
        self.id = id
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.delayAfterMs = max(0, delayAfterMs)
    }

    public var displayString: String {
        let mod = modifiers.symbolsString
        let key = KeyCodeCatalog.displayName(forKeyCode: keyCode)
        return mod.isEmpty ? key : "\(mod)\(key)"
    }
}

public enum ActionCategory: String, CaseIterable, Identifiable, Sendable {
    case remapKey = "Remap to Key"
    case remapMouse = "Remap to Mouse"
    case launchApp = "Launch / Focus App"
    case runShell = "Run Shell Command"
    case openURLOrFile = "Open URL or File"
    case typeText = "Type Text Snippet"
    case keyMacro = "Multi-Key Macro"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .remapKey: return "keyboard"
        case .remapMouse: return "computermouse"
        case .launchApp: return "app.badge"
        case .runShell: return "terminal"
        case .openURLOrFile: return "safari"
        case .typeText: return "text.cursor"
        case .keyMacro: return "bolt.horizontal.fill"
        }
    }

    public var isQuickAction: Bool {
        switch self {
        case .remapKey, .remapMouse: return false
        default: return true
        }
    }
}

public enum MappingAction: Codable, Hashable, Sendable {
    case remapKey(keyCode: UInt16, modifiers: ModifierMask)
    case remapMouseButton(buttonNumber: Int32, modifiers: ModifierMask)
    case launchApp(appPath: String, appName: String)
    case runShellCommand(command: String)
    case openURLOrFile(target: String)
    case typeText(text: String)
    case keyMacro(steps: [MacroStep])

    public var category: ActionCategory {
        switch self {
        case .remapKey: return .remapKey
        case .remapMouseButton: return .remapMouse
        case .launchApp: return .launchApp
        case .runShellCommand: return .runShell
        case .openURLOrFile: return .openURLOrFile
        case .typeText: return .typeText
        case .keyMacro: return .keyMacro
        }
    }

    public var summary: String {
        switch self {
        case .remapKey(let keyCode, let modifiers):
            let mod = modifiers.symbolsString
            let key = KeyCodeCatalog.displayName(forKeyCode: keyCode)
            return mod.isEmpty ? key : "\(mod)\(key)"
        case .remapMouseButton(let buttonNumber, let modifiers):
            let mod = modifiers.symbolsString
            let btn = KeyCodeCatalog.displayName(forMouseButton: buttonNumber)
            return mod.isEmpty ? btn : "\(mod) + \(btn)"
        case .launchApp(_, let appName):
            return "Launch \(appName.isEmpty ? "App" : appName)"
        case .runShellCommand(let command):
            let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
            let firstLine = trimmed.components(separatedBy: .newlines).first ?? ""
            return firstLine.isEmpty ? "Run Shell Script" : "$ \(firstLine)"
        case .openURLOrFile(let target):
            return target.isEmpty ? "Open URL/File" : "Open \(target)"
        case .typeText(let text):
            let preview = text.replacingOccurrences(of: "\n", with: "⏎ ")
            let clipped = preview.count > 28 ? String(preview.prefix(28)) + "…" : preview
            return "Type “\(clipped)”"
        case .keyMacro(let steps):
            if steps.isEmpty { return "Empty Macro" }
            let joined = steps.prefix(4).map(\.displayString).joined(separator: " → ")
            return steps.count > 4 ? "\(joined) (+\(steps.count - 4))" : joined
        }
    }
}
