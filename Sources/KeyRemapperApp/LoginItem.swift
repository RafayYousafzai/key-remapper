import Foundation
import ServiceManagement

/// "Open at Login". On by default, so shortcuts keep working after a restart without any setup.
/// The user's choice is remembered, and the login item is repaired at every launch (for example
/// after the app is moved to Applications).
@MainActor
final class LoginItem: ObservableObject {
    private static let wantsKey = "wantsOpenAtLogin"

    @Published private(set) var isEnabled: Bool

    private var wants: Bool {
        get { UserDefaults.standard.object(forKey: Self.wantsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.wantsKey) }
    }

    init() {
        isEnabled = SMAppService.mainApp.status == .enabled
        ensureRegistered()
    }

    func setEnabled(_ enabled: Bool) {
        wants = enabled
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("KeyRemapper: could not change Open at Login: \(error.localizedDescription)")
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    private func ensureRegistered() {
        guard wants else { return }
        switch SMAppService.mainApp.status {
        case .notRegistered, .notFound:
            do { try SMAppService.mainApp.register() } catch {
                NSLog("KeyRemapper: could not register the login item: \(error.localizedDescription)")
            }
        default:
            break
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
