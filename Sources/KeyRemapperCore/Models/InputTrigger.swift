import Foundation
import CoreGraphics

public enum ScrollDirection: String, Codable, CaseIterable, Hashable, Sendable {
    case up
    case down
    case left
    case right

    public var displayName: String {
        switch self {
        case .up: return "Scroll Up"
        case .down: return "Scroll Down"
        case .left: return "Scroll Left"
        case .right: return "Scroll Right"
        }
    }

    public var symbol: String {
        switch self {
        case .up: return "↑ Scroll Up"
        case .down: return "↓ Scroll Down"
        case .left: return "← Scroll Left"
        case .right: return "→ Scroll Right"
        }
    }
}

public enum TriggerInput: Codable, Hashable, Sendable {
    case key(keyCode: UInt16)
    case mouseButton(buttonNumber: Int32)
    case scrollWheel(direction: ScrollDirection)

    public var displayName: String {
        switch self {
        case .key(let keyCode):
            return KeyCodeCatalog.displayName(forKeyCode: keyCode)
        case .mouseButton(let buttonNumber):
            return KeyCodeCatalog.displayName(forMouseButton: buttonNumber)
        case .scrollWheel(let direction):
            return direction.symbol
        }
    }
}

public struct ModifierMask: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let control = ModifierMask(rawValue: 1 << 0)
    public static let option  = ModifierMask(rawValue: 1 << 1)
    public static let shift   = ModifierMask(rawValue: 1 << 2)
    public static let command = ModifierMask(rawValue: 1 << 3)

    public init(cgFlags: CGEventFlags) {
        var mask: ModifierMask = []
        if cgFlags.contains(.maskControl) { mask.insert(.control) }
        if cgFlags.contains(.maskAlternate) { mask.insert(.option) }
        if cgFlags.contains(.maskShift) { mask.insert(.shift) }
        if cgFlags.contains(.maskCommand) { mask.insert(.command) }
        self = mask
    }

    public var cgEventFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    public var symbolsString: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }

    /// Removes the intrinsic modifier bit represented by a standalone modifier keyCode
    /// so pressing e.g. Right Option alone normalizes to `.key(61)` with empty modifiers.
    public func strippingIntrinsicModifier(forKeyCode keyCode: UInt16) -> ModifierMask {
        var copy = self
        switch keyCode {
        case 54, 55: // Right/Left Command
            copy.remove(.command)
        case 56, 60: // Left/Right Shift
            copy.remove(.shift)
        case 58, 61: // Left/Right Option
            copy.remove(.option)
        case 59, 62: // Left/Right Control
            copy.remove(.control)
        default:
            break
        }
        return copy
    }
}

public struct InputTrigger: Codable, Hashable, Sendable {
    public var input: TriggerInput
    public var modifiers: ModifierMask

    public init(input: TriggerInput, modifiers: ModifierMask = []) {
        if case .key(let keyCode) = input {
            self.input = input
            self.modifiers = modifiers.strippingIntrinsicModifier(forKeyCode: keyCode)
        } else {
            self.input = input
            self.modifiers = modifiers
        }
    }

    public var displayString: String {
        let modStr = modifiers.symbolsString
        if modStr.isEmpty {
            return input.displayName
        }
        switch input {
        case .key:
            return "\(modStr)\(input.displayName)"
        case .mouseButton, .scrollWheel:
            return "\(modStr) + \(input.displayName)"
        }
    }

    /// Hardcoded emergency kill-switch: Ctrl + Option + Cmd + Escape (keyCode 53)
    public var isPanicShortcut: Bool {
        guard case .key(let code) = input, code == 53 else { return false }
        let required: ModifierMask = [.control, .option, .command]
        return modifiers.isSuperset(of: required)
    }

    public var isUnmodifiedLeftClick: Bool {
        guard case .mouseButton(let btn) = input else { return false }
        return btn == 0 && modifiers.isEmpty
    }
}
