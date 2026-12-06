import Foundation
import ServiceManagement

/// „Bei der Anmeldung starten“. Der Zustand liegt bei macOS (`SMAppService`), nicht im Dokument.
@MainActor @Observable
final class LoginItem {
    private(set) var isEnabled = false
    /// Der Benutzer muss das Anmeldeobjekt noch in den Systemeinstellungen erlauben.
    private(set) var needsApproval = false
    private(set) var errorMessage: String?

    /// Liest den aktuellen Zustand von macOS.
    func refresh() {
        switch SMAppService.mainApp.status {
        case .enabled:
            isEnabled = true
            needsApproval = false
        case .requiresApproval:
            isEnabled = true
            needsApproval = true
        default:
            isEnabled = false
            needsApproval = false
        }
    }

    func set(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
