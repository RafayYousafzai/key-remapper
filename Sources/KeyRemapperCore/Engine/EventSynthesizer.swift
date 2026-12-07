import Foundation
import CoreGraphics

public enum EventSynthesizer {
    /// Magic marker ("KRMP") attached to all synthesized CGEvents so EventTapEngine
    /// passes them through untouched and never enters an infinite remap loop.
    public static let synthesizedEventTag: Int64 = 0x4B52_4D50

    public static func isSynthesized(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == synthesizedEventTag
    }

    public static func postKey(keyCode: UInt16, modifiers: ModifierMask, isDown: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(
            keyboardEventSource: source,
            virtualKey: CGKeyCode(keyCode),
            keyDown: isDown
        ) else {
            return
        }
        event.flags = modifiers.cgEventFlags
        event.setIntegerValueField(.eventSourceUserData, value: synthesizedEventTag)
        event.post(tap: .cghidEventTap)
    }

    public static func postKeyTap(keyCode: UInt16, modifiers: ModifierMask) {
        postKey(keyCode: keyCode, modifiers: modifiers, isDown: true)
        postKey(keyCode: keyCode, modifiers: modifiers, isDown: false)
    }

    public static func postMouseButton(buttonNumber: Int32, modifiers: ModifierMask, isDown: Bool) {
        let source = CGEventSource(stateID: .hidSystemState)
        let cursorLocation = CGEvent(source: nil)?.location ?? .zero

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

    public static func postMouseClick(buttonNumber: Int32, modifiers: ModifierMask) {
        postMouseButton(buttonNumber: buttonNumber, modifiers: modifiers, isDown: true)
        postMouseButton(buttonNumber: buttonNumber, modifiers: modifiers, isDown: false)
    }

    public static func typeUnicodeText(_ text: String) {
        guard !text.isEmpty else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        let utf16 = Array(text.utf16)
        let chunkSize = 16

        var index = 0
        while index < utf16.count {
            let end = min(index + chunkSize, utf16.count)
            var slice = Array(utf16[index..<end])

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

            index = end
            if index < utf16.count {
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
