import Foundation
import AppKit

public struct ActivityLogEntry: Identifiable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let ruleName: String
    public let triggerDisplay: String
    public let actionSummary: String
    public let isError: Bool
    public let detailOutput: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        ruleName: String,
        triggerDisplay: String,
        actionSummary: String,
        isError: Bool = false,
        detailOutput: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.ruleName = ruleName
        self.triggerDisplay = triggerDisplay
        self.actionSummary = actionSummary
        self.isError = isError
        self.detailOutput = detailOutput
    }
}

@MainActor
public final class ActivityLogger: ObservableObject {
    @Published public private(set) var entries: [ActivityLogEntry] = []
    private let maxEntries = 100

    public init() {}

    public func log(_ entry: ActivityLogEntry) {
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
    }

    public func clear() {
        entries.removeAll()
    }
}

public final class ActionExecutor: Sendable {
    private let logger: ActivityLogger

    public init(logger: ActivityLogger) {
        self.logger = logger
    }

    public func executeQuickAction(for rule: MappingRule) {
        Task.detached(priority: .userInitiated) { [logger] in
            switch rule.action {
            case .remapKey, .remapMouseButton:
                break

            case .launchApp(let appPath, let appName):
                let result = await Self.openApplication(atPath: appPath, displayName: appName)
                await logger.log(ActivityLogEntry(
                    ruleName: rule.displayTitle,
                    triggerDisplay: rule.trigger.displayString,
                    actionSummary: rule.action.summary,
                    isError: !result.success,
                    detailOutput: result.message
                ))

            case .runShellCommand(let command):
                let result = await Self.runShellCommand(command)
                let output = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                await logger.log(ActivityLogEntry(
                    ruleName: rule.displayTitle,
                    triggerDisplay: rule.trigger.displayString,
                    actionSummary: rule.action.summary,
                    isError: result.exitCode != 0,
                    detailOutput: output.isEmpty ? "Exit code \(result.exitCode)" : output
                ))

            case .openURLOrFile(let target):
                let result = Self.openURLOrFileTarget(target)
                await logger.log(ActivityLogEntry(
                    ruleName: rule.displayTitle,
                    triggerDisplay: rule.trigger.displayString,
                    actionSummary: rule.action.summary,
                    isError: !result.success,
                    detailOutput: result.message
                ))

            case .typeText(let text):
                // Brief settle delay so physical modifier keys don't alter typed characters
                try? await Task.sleep(for: .milliseconds(25))
                EventSynthesizer.typeUnicodeText(text)
                await logger.log(ActivityLogEntry(
                    ruleName: rule.displayTitle,
                    triggerDisplay: rule.trigger.displayString,
                    actionSummary: rule.action.summary
                ))

            case .keyMacro(let steps):
                try? await Task.sleep(for: .milliseconds(25))
                await EventSynthesizer.playMacro(steps)
                await logger.log(ActivityLogEntry(
                    ruleName: rule.displayTitle,
                    triggerDisplay: rule.trigger.displayString,
                    actionSummary: rule.action.summary
                ))
            }
        }
    }

    private static func openApplication(atPath appPath: String, displayName: String) async -> (success: Bool, message: String?) {
        let expanded = (appPath as NSString).expandingTildeInPath
        let appURL = URL(fileURLWithPath: expanded)
        guard FileManager.default.fileExists(atPath: appURL.path) else {
            return (false, "App not found at \(expanded)")
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true

        do {
            _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: config)
            return (true, "Activated \(displayName.isEmpty ? appURL.lastPathComponent : displayName)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public static func resolveURLOrFile(_ rawTarget: String) -> URL? {
        let trimmed = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            let expanded = (trimmed as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded)
        }

        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }

        if trimmed.contains(".") && !trimmed.contains(" ") {
            return URL(string: "https://\(trimmed)")
        }

        return nil
    }

    private static func openURLOrFileTarget(_ target: String) -> (success: Bool, message: String?) {
        guard let url = resolveURLOrFile(target) else {
            return (false, "Invalid URL or file path: \(target)")
        }
        let ok = NSWorkspace.shared.open(url)
        return (ok, ok ? "Opened \(url.absoluteString)" : "Failed to open \(url.absoluteString)")
    }

    public static func runShellCommand(_ command: String, timeoutSeconds: TimeInterval = 30) async -> (exitCode: Int32, output: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (0, "")
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-lc", trimmed]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: (-1, "Failed to start shell: \(error.localizedDescription)"))
                    return
                }

                let timeoutItem = DispatchWorkItem {
                    if process.isRunning {
                        process.terminate()
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutItem)

                // Read everything so the command never blocks, but keep only the start: a command that
                // prints without end must not fill the memory.
                var data = Data()
                while let part = try? pipe.fileHandleForReading.read(upToCount: 65_536), !part.isEmpty {
                    if data.count < 65_536 { data.append(part) }
                }
                process.waitUntilExit()
                timeoutItem.cancel()

                var output = String(decoding: data, as: UTF8.self)
                if output.count > 4096 {
                    output = String(output.prefix(4096)) + "\n… (truncated)"
                }
                continuation.resume(returning: (process.terminationStatus, output))
            }
        }
    }
}
