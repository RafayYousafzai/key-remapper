import XCTest
import CoreGraphics
@testable import KeyRemapperCore

final class KeyRemapperTests: XCTestCase {
    func testStandaloneModifierNormalization() {
        // Right Option (keyCode 61) inherently carries .option in CGEventFlags;
        // InputTrigger must strip .option so standalone Right Option matches cleanly.
        let standaloneRightOpt = InputTrigger(input: .key(keyCode: 61), modifiers: [.option])
        XCTAssertTrue(standaloneRightOpt.modifiers.isEmpty)
        XCTAssertEqual(standaloneRightOpt.displayString, "Right ⌥")

        // Command + Right Option should preserve .command while stripping .option
        let cmdRightOpt = InputTrigger(input: .key(keyCode: 61), modifiers: [.command, .option])
        XCTAssertEqual(cmdRightOpt.modifiers, [.command])
        XCTAssertEqual(cmdRightOpt.displayString, "⌘Right ⌥")
    }

    func testPanicShortcutAndLeftClickSafety() {
        let panic = InputTrigger(input: .key(keyCode: 53), modifiers: [.control, .option, .command])
        XCTAssertTrue(panic.isPanicShortcut)

        let plainEsc = InputTrigger(input: .key(keyCode: 53), modifiers: [])
        XCTAssertFalse(plainEsc.isPanicShortcut)

        let plainLeft = InputTrigger(input: .mouseButton(buttonNumber: 0), modifiers: [])
        XCTAssertTrue(plainLeft.isUnmodifiedLeftClick)

        let optLeft = InputTrigger(input: .mouseButton(buttonNumber: 0), modifiers: [.option])
        XCTAssertFalse(optLeft.isUnmodifiedLeftClick)

        let sideButton = InputTrigger(input: .mouseButton(buttonNumber: 3), modifiers: [])
        XCTAssertFalse(sideButton.isUnmodifiedLeftClick)
    }

    @MainActor
    func testRuleStoreSnapshotConflictAndPersistence() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = tempDir.appendingPathComponent("rules.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = RuleStore(storageURL: fileURL)
        // Clear starter templates
        store.deleteRules(ids: Set(store.rules.map(\.id)))
        XCTAssertTrue(store.rules.isEmpty)

        let trigger = InputTrigger(input: .mouseButton(buttonNumber: 3))
        let rule1 = MappingRule(
            name: "Back Key",
            isEnabled: true,
            trigger: trigger,
            action: .remapKey(keyCode: 33, modifiers: [.command])
        )
        let rule2 = MappingRule(
            name: "Conflicting Macro",
            isEnabled: true,
            trigger: trigger,
            action: .keyMacro(steps: [
                MacroStep(keyCode: 8, modifiers: [.command], delayAfterMs: 25),
                MacroStep(keyCode: 9, modifiers: [.command], delayAfterMs: 0)
            ])
        )
        let scrollRule = MappingRule(
            name: "Option Scroll Volume",
            isEnabled: true,
            trigger: InputTrigger(input: .scrollWheel(direction: .up), modifiers: [.option]),
            action: .typeText(text: "Quick Snippet")
        )

        store.addRule(rule1)
        store.addRule(rule2)
        store.addRule(scrollRule)

        // Both rule1 and rule2 share `trigger`, so both should be flagged as conflicting
        XCTAssertEqual(store.conflictingRuleIDs, [rule1.id, rule2.id])

        // Snapshot lookup should resolve O(1) to the first enabled rule for that trigger
        let snapshot = store.snapshotBox.read()
        XCTAssertTrue(snapshot.isEnabled)
        XCTAssertEqual(snapshot.rulesByTrigger[trigger]?.id, rule1.id)
        XCTAssertEqual(snapshot.rulesByTrigger[scrollRule.trigger]?.id, scrollRule.id)

        // Reload from disk in a fresh RuleStore instance to verify JSON persistence
        let reloaded = RuleStore(storageURL: fileURL)
        XCTAssertEqual(reloaded.rules.count, 3)
        XCTAssertEqual(reloaded.rules[1].action, rule2.action)
    }

    @MainActor
    func testUnreadableRulesFileIsKept() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let fileURL = tempDir.appendingPathComponent("rules.json")
        let damaged = Data("{\"version\": 1, \"rules\": [".utf8)
        try damaged.write(to: fileURL)

        let store = RuleStore(storageURL: fileURL)
        XCTAssertTrue(store.rules.isEmpty)
        store.addRule(MappingRule(trigger: InputTrigger(input: .key(keyCode: 1)), action: .typeText(text: "x")))

        let kept = try XCTUnwrap(store.unreadableFileURL)
        XCTAssertEqual(try Data(contentsOf: kept), damaged)
        XCTAssertEqual(RuleStore(storageURL: fileURL).rules.count, 1)
    }

    @MainActor
    func testImportGivesDuplicateRulesTheirOwnIDs() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = RuleStore(storageURL: tempDir.appendingPathComponent("rules.json"))
        let rule = MappingRule(trigger: InputTrigger(input: .key(keyCode: 1)), action: .typeText(text: "x"))
        let data = try JSONEncoder().encode(PersistedConfiguration(rules: [rule, rule]))
        try store.importJSONData(data)
        XCTAssertEqual(Set(store.rules.map(\.id)).count, store.rules.count)
    }

    func testTypedTextNeverSplitsACharacter() {
        let text = String(repeating: "a", count: 15) + "😀 family: 👨‍👩‍👧‍👦 done, " + String(repeating: "é", count: 40)
        let chunks = EventSynthesizer.typingChunks(text)
        XCTAssertEqual(chunks.map { String(decoding: $0, as: UTF16.self) }.joined(), text)
        for chunk in chunks {
            XCTAssertFalse(String(decoding: chunk, as: UTF16.self).contains("\u{FFFD}"))
        }
        XCTAssertTrue(EventSynthesizer.typingChunks("").isEmpty)
    }

    func testEndlessShellOutputIsCapped() async {
        let result = await ActionExecutor.runShellCommand("yes barkit", timeoutSeconds: 1)
        XCTAssertNotEqual(result.exitCode, 0)
        XCTAssertLessThan(result.output.count, 5_000)
        XCTAssertTrue(result.output.hasPrefix("barkit"))
    }

    func testURLAndFileResolution() {
        XCTAssertEqual(
            ActionExecutor.resolveURLOrFile("github.com")?.absoluteString,
            "https://github.com"
        )
        XCTAssertEqual(
            ActionExecutor.resolveURLOrFile("https://apple.com/macos")?.absoluteString,
            "https://apple.com/macos"
        )
        XCTAssertEqual(
            ActionExecutor.resolveURLOrFile("/Applications/Safari.app")?.path,
            "/Applications/Safari.app"
        )
        XCTAssertNil(ActionExecutor.resolveURLOrFile("   "))
    }

    func testShellCommandExecution() async {
        let result = await ActionExecutor.runShellCommand("printf 'remapper-ok'")
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.output, "remapper-ok")
    }

    func testSynthesizedEventLoopTagging() throws {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        XCTAssertFalse(EventSynthesizer.isSynthesized(event))

        event.setIntegerValueField(.eventSourceUserData, value: EventSynthesizer.synthesizedEventTag)
        XCTAssertTrue(EventSynthesizer.isSynthesized(event))
    }
}
