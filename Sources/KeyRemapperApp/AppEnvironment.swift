import Foundation
import SwiftUI
import Combine
import KeyRemapperCore

@MainActor
final class AppEnvironment: ObservableObject {
    static let shared = AppEnvironment()

    let ruleStore: RuleStore
    let permissionManager: PermissionManager
    let activityLogger: ActivityLogger
    let actionExecutor: ActionExecutor
    let engine: EventTapEngine

    @Published var panicAlertTriggered: Bool = false
    private var cancellables: Set<AnyCancellable> = []

    init() {
        let store = RuleStore()
        let permissions = PermissionManager()
        let logger = ActivityLogger()
        let executor = ActionExecutor(logger: logger)
        let tapEngine = EventTapEngine(
            snapshotBox: store.snapshotBox,
            actionExecutor: executor,
            logger: logger
        )

        self.ruleStore = store
        self.permissionManager = permissions
        self.activityLogger = logger
        self.actionExecutor = executor
        self.engine = tapEngine

        // Forward nested ObservableObject changes and automatically sync the hardware tap
        // (auto-disabling the tap when paused or 0 rules are enabled, and excluding Left Click unless mapped)
        store.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                Task { @MainActor [weak self] in
                    self?.engine.syncWithRules()
                }
            }
            .store(in: &cancellables)
        permissions.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        tapEngine.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        logger.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        permissions.onAccessibilityGranted = { [weak self] in
            Task { @MainActor in
                self?.engine.start()
            }
        }

        tapEngine.onPanicTriggered = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.ruleStore.isEngineEnabled = false
                self.panicAlertTriggered = true
                self.activityLogger.log(ActivityLogEntry(
                    ruleName: "Emergency Stop (⌃⌥⌘⎋)",
                    triggerDisplay: "⌃⌥⌘Escape ⎋",
                    actionSummary: "Paused all remapping",
                    isError: true,
                    detailOutput: "Emergency shortcut pressed. Toggle Master Switch on to resume."
                ))
            }
        }

        _ = tapEngine.start()
    }
}
