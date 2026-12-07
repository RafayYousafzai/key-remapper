import Foundation
import ApplicationServices
import AppKit

@MainActor
public final class PermissionManager: ObservableObject {
    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isInputMonitoringGranted: Bool = false

    private var pollTimer: Timer?
    public var onAccessibilityGranted: (() -> Void)?

    public init() {
        refreshStatus()
        startPollingIfNeeded()
    }

    public func refreshStatus() {
        let wasGranted = isAccessibilityGranted
        let nowGranted = AXIsProcessTrusted()
        isAccessibilityGranted = nowGranted
        isInputMonitoringGranted = CGPreflightListenEventAccess()

        if !wasGranted && nowGranted {
            onAccessibilityGranted?()
        }

        if nowGranted {
            pollTimer?.invalidate()
            pollTimer = nil
        } else {
            startPollingIfNeeded()
        }
    }

    public func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        isAccessibilityGranted = trusted

        if !trusted {
            openAccessibilitySettings()
            startPollingIfNeeded()
        } else {
            onAccessibilityGranted?()
        }
    }

    public func requestInputMonitoringPermission() {
        _ = CGRequestListenEventAccess()
        refreshStatus()
        if !isInputMonitoringGranted {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Resets any stale TCC Accessibility entry left over from a previous ad-hoc build,
    /// running off the main thread so the UI never blocks.
    public func resetAndRequestAccessibilityPermission(beforeReset: (() -> Void)? = nil) {
        beforeReset?()
        let bundleID = Bundle.main.bundleIdentifier ?? "com.rafaykhan.KeyRemapper"
        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", "Accessibility", bundleID]
            try? process.run()
            process.waitUntilExit()
            await MainActor.run { [weak self] in
                self?.refreshStatus()
                self?.requestAccessibilityPermission()
            }
        }
    }

    private func startPollingIfNeeded() {
        guard pollTimer == nil, !isAccessibilityGranted else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshStatus()
            }
        }
    }
}
