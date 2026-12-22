import Foundation

public struct RuleSnapshot: Sendable {
    public let isEnabled: Bool
    public let rulesByTrigger: [InputTrigger: MappingRule]

    public init(isEnabled: Bool, rulesByTrigger: [InputTrigger: MappingRule]) {
        self.isEnabled = isEnabled
        self.rulesByTrigger = rulesByTrigger
    }

    public static let empty = RuleSnapshot(isEnabled: false, rulesByTrigger: [:])
}

/// Thread-safe box allowing the CGEventTap callback thread to read the active RuleSnapshot
/// in O(1) without hopping to the MainActor or blocking.
public final class RuleSnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var snapshot: RuleSnapshot = .empty

    public init(initial: RuleSnapshot = .empty) {
        self.snapshot = initial
    }

    public func read() -> RuleSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return snapshot
    }

    public func write(_ newSnapshot: RuleSnapshot) {
        lock.lock()
        snapshot = newSnapshot
        lock.unlock()
    }
}

public struct PersistedConfiguration: Codable, Sendable {
    public var version: Int
    public var isEngineEnabled: Bool
    public var rules: [MappingRule]

    public init(version: Int = 1, isEngineEnabled: Bool = true, rules: [MappingRule] = []) {
        self.version = version
        self.isEngineEnabled = isEngineEnabled
        self.rules = rules
    }
}

@MainActor
public final class RuleStore: ObservableObject {
    @Published public private(set) var rules: [MappingRule] = []
    @Published public var isEngineEnabled: Bool = true {
        didSet {
            guard !isLoading, oldValue != isEngineEnabled else { return }
            rebuildSnapshotAndSave()
        }
    }

    /// Writes happen off the main thread, in order. `load()` drains it first,
    /// so a fresh store always sees the latest save.
    private static let ioQueue = DispatchQueue(label: "com.rafaykhan.KeyRemapper.rules-io", qos: .utility)
    private var isLoading = false
    @Published public private(set) var conflictingRuleIDs: Set<UUID> = []

    public let snapshotBox = RuleSnapshotBox()
    public let storageURL: URL
    /// Where a rules file that couldn't be read was kept, if that happened at launch.
    public private(set) var unreadableFileURL: URL?

    public init(storageURL: URL? = nil) {
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("KeyRemapper", isDirectory: true)
            self.storageURL = dir.appendingPathComponent("rules.json")
        }
        load()
    }

    public func load() {
        isLoading = true
        defer { isLoading = false }
        Self.ioQueue.sync {}
        let fm = FileManager.default
        guard fm.fileExists(atPath: storageURL.path) else {
            // Seed with disabled sample templates on first launch so user sees examples immediately
            self.rules = Self.defaultStarterRules()
            self.isEngineEnabled = true
            rebuildSnapshot()
            saveToDisk()
            return
        }

        do {
            let data = try Data(contentsOf: storageURL)
            let decoded = try JSONDecoder().decode(PersistedConfiguration.self, from: data)
            self.rules = decoded.rules
            self.isEngineEnabled = decoded.isEngineEnabled
            rebuildSnapshot()
        } catch {
            // Keep the unreadable file: the next save would otherwise replace every rule in it.
            let kept = storageURL.deletingLastPathComponent()
                .appendingPathComponent("rules-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            if (try? fm.moveItem(at: storageURL, to: kept)) != nil { unreadableFileURL = kept }
            self.rules = []
            rebuildSnapshot()
        }
    }

    public func addRule(_ rule: MappingRule) {
        rules.append(rule)
        rebuildSnapshotAndSave()
    }

    public func updateRule(_ rule: MappingRule) {
        guard let idx = rules.firstIndex(where: { $0.id == rule.id }) else {
            addRule(rule)
            return
        }
        rules[idx] = rule
        rebuildSnapshotAndSave()
    }

    public func deleteRules(ids: Set<UUID>) {
        rules.removeAll { ids.contains($0.id) }
        rebuildSnapshotAndSave()
    }

    public func toggleRule(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].isEnabled.toggle()
        rebuildSnapshotAndSave()
    }

    public func exportJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let config = PersistedConfiguration(version: 1, isEngineEnabled: isEngineEnabled, rules: rules)
        return try encoder.encode(config)
    }

    public func importJSONData(_ data: Data, replaceExisting: Bool = false) throws {
        let decoded = try JSONDecoder().decode(PersistedConfiguration.self, from: data)
        if replaceExisting {
            rules = decoded.rules
        } else {
            var usedIDs = Set(rules.map(\.id))
            for var imported in decoded.rules {
                if !usedIDs.insert(imported.id).inserted {
                    imported.id = UUID()
                    usedIDs.insert(imported.id)
                }
                rules.append(imported)
            }
        }
        rebuildSnapshotAndSave()
    }

    private func rebuildSnapshotAndSave() {
        rebuildSnapshot()
        saveToDisk()
    }

    private func rebuildSnapshot() {
        var lookup: [InputTrigger: MappingRule] = [:]
        var seenTriggers: [InputTrigger: UUID] = [:]
        var conflicts: Set<UUID> = []

        for rule in rules where rule.isEnabled {
            if let firstID = seenTriggers[rule.trigger] {
                conflicts.insert(firstID)
                conflicts.insert(rule.id)
            } else {
                seenTriggers[rule.trigger] = rule.id
                lookup[rule.trigger] = rule
            }
        }

        if conflictingRuleIDs != conflicts { conflictingRuleIDs = conflicts }
        snapshotBox.write(RuleSnapshot(isEnabled: isEngineEnabled, rulesByTrigger: lookup))
    }

    private func saveToDisk() {
        let config = PersistedConfiguration(version: 1, isEngineEnabled: isEngineEnabled, rules: rules)
        guard let data = try? JSONEncoder().encode(config) else { return } // compact; export stays pretty
        let url = storageURL
        Self.ioQueue.async {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try data.write(to: url, options: .atomic)
            } catch {
                #if DEBUG
                print("Failed to persist rules: \(error)")
                #endif
            }
        }
    }

    public static func defaultStarterRules() -> [MappingRule] {
        [
            MappingRule(
                isEnabled: false,
                trigger: InputTrigger(input: .mouseButton(buttonNumber: 3)),
                action: .remapKey(keyCode: 33, modifiers: [.command])
            ),
            MappingRule(
                isEnabled: false,
                trigger: InputTrigger(input: .mouseButton(buttonNumber: 4)),
                action: .remapKey(keyCode: 30, modifiers: [.command])
            ),
            MappingRule(
                isEnabled: false,
                trigger: InputTrigger(input: .key(keyCode: 61)),
                action: .launchApp(appPath: "/System/Applications/Utilities/Terminal.app", appName: "Terminal")
            )
        ]
    }
}
