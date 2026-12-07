import Foundation

public struct MappingRule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var trigger: InputTrigger
    public var action: MappingAction
    public var passThroughOriginal: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String = "",
        isEnabled: Bool = true,
        trigger: InputTrigger,
        action: MappingAction,
        passThroughOriginal: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.action = action
        self.passThroughOriginal = passThroughOriginal
        self.createdAt = createdAt
    }

    public var displayTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return "\(trigger.displayString) → \(action.summary)"
    }
}
