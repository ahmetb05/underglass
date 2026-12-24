import Combine
import ServiceManagement

/// Whether macOS opens Underglass at login. macOS keeps this setting itself, so it is asked for rather than stored.
@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var failed = false

    var isEnabled: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                failed = false
            } catch {
                failed = true
            }
        }
    }
}
