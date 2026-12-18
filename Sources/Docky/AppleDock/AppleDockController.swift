import AppKit
import DockyCore
import os

/// Wendet die gewählte Einstellung auf das Apple-Dock an und meldet Fehler.
@MainActor
final class AppleDockController {
    private let model: AppModel
    private let preferences = SystemDockPreferences()
    private let manager: AppleDockManager
    private var applied: AppleDockMode?
    private var isTerminating = false
    private let logger = Logger(subsystem: "local.docky.Docky", category: "appledock")

    private(set) var info = AppleDockInfo()

    init(model: AppModel) {
        self.model = model
        manager = AppleDockManager(
            preferences: preferences,
            backupURL: model.fileURL.deletingLastPathComponent()
                .appending(path: "apple-dock-backup.json")
        )
        info = preferences.info()
    }

    /// Ist Docky ausgeschaltet, bleibt das Apple-Dock, wie es war.
    private var wanted: AppleDockMode {
        model.document.isAnyBarEnabled ? model.document.settings.appleDock : .parallel
    }

    /// Reagiert nur auf Änderungen, damit ein Fehler nicht bei jedem Regler erneut erscheint.
    /// Beim ersten Aufruf wird auch eine nach einem Absturz liegen gebliebene Änderung behoben.
    func update() {
        guard !isTerminating, wanted != applied else { return }
        apply()
    }

    func retry() {
        apply()
    }

    func refreshInfo() {
        info = preferences.info()
    }

    private func apply() {
        let mode = wanted
        applied = mode
        do {
            try manager.apply(mode)
            model.appleDockError = nil
        } catch {
            logger.error("Apple-Dock: \(String(describing: error), privacy: .public)")
            model.appleDockError = message(for: error)
            // Erst nach dem laufenden Vorgang fragen.
            DispatchQueue.main.async { [weak self] in
                guard let self, !isTerminating, model.appleDockError != nil else { return }
                if askToRetry(confirm: "button.cancel") { retry() }
            }
        }
        refreshInfo()
    }

    /// Stellt vor dem Beenden alles wieder her.
    func restoreForTermination() {
        isTerminating = true
        while true {
            do {
                try manager.apply(.parallel)
                return
            } catch {
                logger.error("Wiederherstellen: \(String(describing: error), privacy: .public)")
                model.appleDockError = message(for: error)
                // Die Sicherung bleibt; der nächste Start versucht es wieder.
                if !askToRetry(confirm: "appleDock.quitAnyway") { return }
            }
        }
    }

    private func askToRetry(confirm: String.LocalizationValue) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "appleDock.error.title", bundle: .docky)
        alert.informativeText = model.appleDockError ?? ""
        alert.addButton(withTitle: String(localized: "appleDock.retry", bundle: .docky))
        alert.addButton(withTitle: String(localized: confirm, bundle: .docky))
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func message(for error: any Error) -> String {
        switch error {
        case AppleDockManager.Failure.backupUnreadable:
            String(
                localized: "appleDock.error.backup \(manager.backupURL.path(percentEncoded: false))",
                bundle: .docky
            )
        case AppleDockManager.Failure.writeFailed, SystemDockPreferences.Failure.unsupportedValue:
            String(localized: "appleDock.error.write", bundle: .docky)
        case SystemDockPreferences.Failure.restartFailed:
            String(localized: "appleDock.error.restart", bundle: .docky)
        default:
            error.localizedDescription
        }
    }

    // MARK: - Apps übernehmen

    func setImportsApps(_ imports: Bool) {
        var document = model.document
        document.settings.importsAppleDockApps = imports
        if imports {
            document.importApps(preferences.pinnedApps(), to: document.settings.appleDockImportTarget)
        } else {
            document.removeImportedApps()
        }
        model.document = document
    }

    /// Ändert, wohin die Apps kommen; schon übernommene wandern mit.
    func setImportTarget(_ target: BarTarget) {
        var document = model.document
        document.settings.appleDockImportTarget = target
        if document.settings.importsAppleDockApps {
            document.removeImportedApps()
            document.importApps(preferences.pinnedApps(), to: target)
        }
        model.document = document
    }
}
