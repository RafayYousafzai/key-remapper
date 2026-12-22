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
    let loginItem = LoginItem()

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
                self?.scheduleEngineSync()
            }
            .store(in: &cancellables)
        permissions.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        loginItem.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        tapEngine.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        // The activity logger is NOT forwarded: every remapped keypress logs an entry, and
        // forwarding it would re-render the whole app. Only the activity list observes it.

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

        // Show the permission banner again and wait for it to be granted.
        tapEngine.onPermissionLost = { [weak self] in
            Task { @MainActor [weak self] in
                self?.permissionManager.refreshStatus()
                self?.engine.syncWithRules()
            }
        }

        if let kept = store.unreadableFileURL {
            logger.log(ActivityLogEntry(
                ruleName: "Shortcuts file",
                triggerDisplay: "",
                actionSummary: "Your shortcuts couldn't be read",
                isError: true,
                detailOutput: "The old file is kept at \(kept.path)"
            ))
        }

        _ = tapEngine.start()
    }

    private var engineSyncPending = false

    /// Coalesces the several publishes one rule edit makes into a single tap re-sync.
    private func scheduleEngineSync() {
        guard !engineSyncPending else { return }
        engineSyncPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.engineSyncPending = false
            self.engine.syncWithRules()
        }
    }

    /// Master switch. The rule store change re-syncs the event tap (see the sink above).
    func setEngineEnabled(_ enabled: Bool) {
        guard ruleStore.isEngineEnabled != enabled else { return }
        ruleStore.isEngineEnabled = enabled
    }
}
