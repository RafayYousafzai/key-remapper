import Foundation

public struct KeyCodeCatalog {
    public struct KeyInfo: Sendable, Hashable {
        public let code: UInt16
        public let name: String
        public let category: String
    }

    public static let allKeys: [KeyInfo] = [
        // Letters
        .init(code: 0, name: "A", category: "Letters"),
        .init(code: 11, name: "B", category: "Letters"),
        .init(code: 8, name: "C", category: "Letters"),
        .init(code: 2, name: "D", category: "Letters"),
        .init(code: 14, name: "E", category: "Letters"),
        .init(code: 3, name: "F", category: "Letters"),
        .init(code: 5, name: "G", category: "Letters"),
        .init(code: 4, name: "H", category: "Letters"),
        .init(code: 34, name: "I", category: "Letters"),
        .init(code: 38, name: "J", category: "Letters"),
        .init(code: 40, name: "K", category: "Letters"),
        .init(code: 37, name: "L", category: "Letters"),
        .init(code: 46, name: "M", category: "Letters"),
        .init(code: 45, name: "N", category: "Letters"),
        .init(code: 31, name: "O", category: "Letters"),
        .init(code: 35, name: "P", category: "Letters"),
        .init(code: 12, name: "Q", category: "Letters"),
        .init(code: 15, name: "R", category: "Letters"),
        .init(code: 1, name: "S", category: "Letters"),
        .init(code: 17, name: "T", category: "Letters"),
        .init(code: 32, name: "U", category: "Letters"),
        .init(code: 9, name: "V", category: "Letters"),
        .init(code: 13, name: "W", category: "Letters"),
        .init(code: 7, name: "X", category: "Letters"),
        .init(code: 16, name: "Y", category: "Letters"),
        .init(code: 6, name: "Z", category: "Letters"),

        // Numbers & Symbols
        .init(code: 29, name: "0", category: "Numbers & Symbols"),
        .init(code: 18, name: "1", category: "Numbers & Symbols"),
        .init(code: 19, name: "2", category: "Numbers & Symbols"),
        .init(code: 20, name: "3", category: "Numbers & Symbols"),
        .init(code: 21, name: "4", category: "Numbers & Symbols"),
        .init(code: 23, name: "5", category: "Numbers & Symbols"),
        .init(code: 22, name: "6", category: "Numbers & Symbols"),
        .init(code: 26, name: "7", category: "Numbers & Symbols"),
        .init(code: 28, name: "8", category: "Numbers & Symbols"),
        .init(code: 25, name: "9", category: "Numbers & Symbols"),
        .init(code: 27, name: "-", category: "Numbers & Symbols"),
        .init(code: 24, name: "=", category: "Numbers & Symbols"),
        .init(code: 33, name: "[", category: "Numbers & Symbols"),
        .init(code: 30, name: "]", category: "Numbers & Symbols"),
        .init(code: 42, name: "\\", category: "Numbers & Symbols"),
        .init(code: 41, name: ";", category: "Numbers & Symbols"),
        .init(code: 39, name: "'", category: "Numbers & Symbols"),
        .init(code: 43, name: ",", category: "Numbers & Symbols"),
        .init(code: 47, name: ".", category: "Numbers & Symbols"),
        .init(code: 44, name: "/", category: "Numbers & Symbols"),
        .init(code: 50, name: "`", category: "Numbers & Symbols"),

        // Special & Navigation
        .init(code: 36, name: "Return ↩", category: "Navigation & Editing"),
        .init(code: 48, name: "Tab ⇥", category: "Navigation & Editing"),
        .init(code: 49, name: "Space", category: "Navigation & Editing"),
        .init(code: 51, name: "Delete ⌫", category: "Navigation & Editing"),
        .init(code: 117, name: "Forward Delete ⌦", category: "Navigation & Editing"),
        .init(code: 53, name: "Escape ⎋", category: "Navigation & Editing"),
        .init(code: 123, name: "← Left", category: "Navigation & Editing"),
        .init(code: 124, name: "→ Right", category: "Navigation & Editing"),
        .init(code: 125, name: "↓ Down", category: "Navigation & Editing"),
        .init(code: 126, name: "↑ Up", category: "Navigation & Editing"),
        .init(code: 115, name: "Home", category: "Navigation & Editing"),
        .init(code: 119, name: "End", category: "Navigation & Editing"),
        .init(code: 116, name: "Page Up", category: "Navigation & Editing"),
        .init(code: 121, name: "Page Down", category: "Navigation & Editing"),

        // Modifiers
        .init(code: 55, name: "Left ⌘", category: "Modifiers"),
        .init(code: 54, name: "Right ⌘", category: "Modifiers"),
        .init(code: 56, name: "Left ⇧", category: "Modifiers"),
        .init(code: 60, name: "Right ⇧", category: "Modifiers"),
        .init(code: 58, name: "Left ⌥", category: "Modifiers"),
        .init(code: 61, name: "Right ⌥", category: "Modifiers"),
        .init(code: 59, name: "Left ⌃", category: "Modifiers"),
        .init(code: 62, name: "Right ⌃", category: "Modifiers"),
        .init(code: 57, name: "Caps ⇪", category: "Modifiers"),
        .init(code: 63, name: "Fn", category: "Modifiers"),

        // Function Keys
        .init(code: 122, name: "F1", category: "Function Keys"),
        .init(code: 120, name: "F2", category: "Function Keys"),
        .init(code: 99, name: "F3", category: "Function Keys"),
        .init(code: 118, name: "F4", category: "Function Keys"),
        .init(code: 96, name: "F5", category: "Function Keys"),
        .init(code: 97, name: "F6", category: "Function Keys"),
        .init(code: 98, name: "F7", category: "Function Keys"),
        .init(code: 100, name: "F8", category: "Function Keys"),
        .init(code: 101, name: "F9", category: "Function Keys"),
        .init(code: 109, name: "F10", category: "Function Keys"),
        .init(code: 103, name: "F11", category: "Function Keys"),
        .init(code: 111, name: "F12", category: "Function Keys"),
        .init(code: 105, name: "F13", category: "Function Keys"),
        .init(code: 107, name: "F14", category: "Function Keys"),
        .init(code: 113, name: "F15", category: "Function Keys"),
        .init(code: 106, name: "F16", category: "Function Keys"),
        .init(code: 64, name: "F17", category: "Function Keys"),
        .init(code: 79, name: "F18", category: "Function Keys"),
        .init(code: 80, name: "F19", category: "Function Keys"),
        .init(code: 90, name: "F20", category: "Function Keys"),

        // Keypad
        .init(code: 82, name: "Keypad 0", category: "Keypad"),
        .init(code: 83, name: "Keypad 1", category: "Keypad"),
        .init(code: 84, name: "Keypad 2", category: "Keypad"),
        .init(code: 85, name: "Keypad 3", category: "Keypad"),
        .init(code: 86, name: "Keypad 4", category: "Keypad"),
        .init(code: 87, name: "Keypad 5", category: "Keypad"),
        .init(code: 88, name: "Keypad 6", category: "Keypad"),
        .init(code: 89, name: "Keypad 7", category: "Keypad"),
        .init(code: 91, name: "Keypad 8", category: "Keypad"),
        .init(code: 92, name: "Keypad 9", category: "Keypad"),
        .init(code: 65, name: "Keypad .", category: "Keypad"),
        .init(code: 67, name: "Keypad *", category: "Keypad"),
        .init(code: 69, name: "Keypad +", category: "Keypad"),
        .init(code: 71, name: "Keypad Clear", category: "Keypad"),
        .init(code: 75, name: "Keypad /", category: "Keypad"),
        .init(code: 76, name: "Keypad Enter", category: "Keypad"),
        .init(code: 78, name: "Keypad -", category: "Keypad"),
        .init(code: 81, name: "Keypad =", category: "Keypad")
    ]

    private static let keyNameByCode: [UInt16: String] = {
        Dictionary(uniqueKeysWithValues: allKeys.map { ($0.code, $0.name) })
    }()

    public static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    public static func isModifierKey(_ keyCode: UInt16) -> Bool {
        modifierKeyCodes.contains(keyCode)
    }

    public static func displayName(forKeyCode keyCode: UInt16) -> String {
        keyNameByCode[keyCode] ?? "Key #\(keyCode)"
    }

    public static func displayName(forMouseButton buttonNumber: Int32) -> String {
        switch buttonNumber {
        case 0: return "Left Click"
        case 1: return "Right Click"
        case 2: return "Middle Click"
        case 3: return "Mouse 4"
        case 4: return "Mouse 5"
        default: return "Mouse \(buttonNumber + 1)"
        }
    }

    public static let commonMouseButtons: [(number: Int32, name: String)] = [
        (0, "Left Click"),
        (1, "Right Click"),
        (2, "Middle Click"),
        (3, "Mouse 4 (Back)"),
        (4, "Mouse 5 (Forward)"),
        (5, "Mouse 6"),
        (6, "Mouse 7"),
        (7, "Mouse 8")
    ]
}
