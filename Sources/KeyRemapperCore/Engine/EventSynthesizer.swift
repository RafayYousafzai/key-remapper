import Foundation
import CoreGraphics

public enum EventSynthesizer {
    /// Magic marker ("KRMP") attached to all synthesized CGEvents so EventTapEngine
    /// passes them through untouched and never enters an infinite remap loop.
    public static let synthesizedEventTag: Int64 = 0x4B52_4D50

    public static func isSynthesized(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == synthesizedEventTag
    }

    /// One shared source instead of allocating a new one for every synthesized event.
    nonisolated(unsafe) private static let source = CGEventSource(stateID: .hidSystemState)

    public static func postKey(keyCode: UInt16, modifiers: ModifierMask, isDown: Bool, isRepeat: Bool = false) {
        guard let event = CGEvent(
            keyboardEventSource: source,
            virtualKey: CGKeyCode(keyCode),
            keyDown: isDown
        ) else {
            return
        }
        event.flags = modifiers.cgEventFlags
        if isRepeat { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        event.setIntegerValueField(.eventSourceUserData, value: synthesizedEventTag)
        event.post(tap: .cghidEventTap)
    }

    public static func postKeyTap(keyCode: UInt16, modifiers: ModifierMask) {
        postKey(keyCode: keyCode, modifiers: modifiers, isDown: true)
        postKey(keyCode: keyCode, modifiers: modifiers, isDown: false)
    }

    public static func postMouseButton(
        buttonNumber: Int32,
        modifiers: ModifierMask,
        isDown: Bool,
        at location: CGPoint? = nil
    ) {
        let cursorLocation = location ?? CGEvent(source: nil)?.location ?? .zero

        let mouseType: CGEventType
        let cgButton: CGMouseButton

        switch buttonNumber {
        case 0:
            mouseType = isDown ? .leftMouseDown : .leftMouseUp
            cgButton = .left
        case 1:
            mouseType = isDown ? .rightMouseDown : .rightMouseUp
            cgButton = .right
        default:
            mouseType = isDown ? .otherMouseDown : .otherMouseUp
            cgButton = .center
        }

        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: mouseType,
            mouseCursorPosition: cursorLocation,
            mouseButton: cgButton
        ) else {
            return
        }

        if buttonNumber >= 2 {
            event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(buttonNumber))
        }
        if isDown {
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        event.flags = modifiers.cgEventFlags
        event.setIntegerValueField(.eventSourceUserData, value: synthesizedEventTag)
        event.post(tap: .cghidEventTap)
    }

    public static func postMouseClick(buttonNumber: Int32, modifiers: ModifierMask, at location: CGPoint? = nil) {
        postMouseButton(buttonNumber: buttonNumber, modifiers: modifiers, isDown: true, at: location)
        postMouseButton(buttonNumber: buttonNumber, modifiers: modifiers, isDown: false, at: location)
    }

    /// Splits text into pieces of about `limit` UTF-16 units (one event carries only a few), never
    /// inside a character: half an emoji would arrive as garbage. One long character stays whole.
    static func typingChunks(_ text: String, limit: Int = 16) -> [[UInt16]] {
        var chunks: [[UInt16]] = []
        var current: [UInt16] = []
        for character in text {
            let units = Array(character.utf16)
            if !current.isEmpty, current.count + units.count > limit {
                chunks.append(current)
                current = []
            }
            current += units
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    public static func typeUnicodeText(_ text: String) {
        let chunks = typingChunks(text)
        for (index, chunk) in chunks.enumerated() {
            var slice = chunk
            if let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
               let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) {
                down.flags = []
                up.flags = []
                down.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
                up.keyboardSetUnicodeString(stringLength: slice.count, unicodeString: &slice)
                down.setIntegerValueField(.eventSourceUserData, value: synthesizedEventTag)
                up.setIntegerValueField(.eventSourceUserData, value: synthesizedEventTag)
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }

            if index < chunks.count - 1 {
                usleep(2_000)
            }
        }
    }

    public static func playMacro(_ steps: [MacroStep]) async {
        for step in steps {
            postKeyTap(keyCode: step.keyCode, modifiers: step.modifiers)
            if step.delayAfterMs > 0 {
                try? await Task.sleep(for: .milliseconds(step.delayAfterMs))
            }
        }
    }
}
