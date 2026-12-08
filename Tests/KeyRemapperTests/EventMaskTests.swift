import XCTest
import CoreGraphics
@testable import KeyRemapperCore

final class EventMaskTests: XCTestCase {
    private func bit(_ t: CGEventType) -> CGEventMask { 1 << t.rawValue }

    private func snapshot(_ inputs: [TriggerInput]) -> RuleSnapshot {
        var lookup: [InputTrigger: MappingRule] = [:]
        for input in inputs {
            let trigger = InputTrigger(input: input)
            lookup[trigger] = MappingRule(isEnabled: true, trigger: trigger, action: .remapKey(keyCode: 0, modifiers: []))
        }
        return RuleSnapshot(isEnabled: true, rulesByTrigger: lookup)
    }

    func testKeyOnlyRulesNeverSeeMouseOrScroll() {
        let mask = EventTapEngine.eventMask(for: snapshot([.key(keyCode: 61)]), capturing: false)
        XCTAssertNotEqual(mask & bit(.keyDown), 0)
        XCTAssertNotEqual(mask & bit(.flagsChanged), 0)
        XCTAssertEqual(mask & bit(.scrollWheel), 0, "Trackpad scrolling must not pass through the tap")
        XCTAssertEqual(mask & bit(.leftMouseDown), 0)
        XCTAssertEqual(mask & bit(.rightMouseDown), 0)
        XCTAssertEqual(mask & bit(.otherMouseDown), 0)
    }

    func testMouseAndScrollRulesAddOnlyWhatTheyNeed() {
        let mask = EventTapEngine.eventMask(
            for: snapshot([.mouseButton(buttonNumber: 3), .scrollWheel(direction: .up)]),
            capturing: false
        )
        XCTAssertNotEqual(mask & bit(.otherMouseDown), 0)
        XCTAssertNotEqual(mask & bit(.otherMouseUp), 0)
        XCTAssertNotEqual(mask & bit(.scrollWheel), 0)
        XCTAssertEqual(mask & bit(.leftMouseDown), 0)
        XCTAssertEqual(mask & bit(.rightMouseDown), 0)
    }

    func testCapturingListensBroadlyButNeverToPlainLeftClicks() {
        let mask = EventTapEngine.eventMask(for: snapshot([]), capturing: true)
        XCTAssertNotEqual(mask & bit(.rightMouseDown), 0)
        XCTAssertNotEqual(mask & bit(.otherMouseDown), 0)
        XCTAssertNotEqual(mask & bit(.scrollWheel), 0)
        XCTAssertEqual(mask & bit(.leftMouseDown), 0)
    }
}
