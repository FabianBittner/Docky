import AppKit
import DockyCore
import Observation
import os

/// Sucht beim Start und stündlich nach neuen Ständen und installiert sie auf Klick.
@MainActor @Observable
final class UpdateService {
    enum Activity: Equatable {
        case idle, checking, updating(UpdateStep), restarting
    }

    enum Failure: Equatable {
        case update(UpdateError)
        /// Der Helfer für den Tausch ließ sich nicht starten.
        case restart(String)
        case other(String)
    }

    /// Bleibt auch dann stehen, wenn eine spätere Prüfung scheitert.
    private(set) var isUpdateAvailable = false
    private(set) var activity = Activity.idle
    private(set) var checkError: UpdateError?
    private(set) var updateFailure: Failure?
    private(set) var lastCheck: Date?

    /// `nil`, wenn die App nicht von `scripts/build-app.sh` aus einem Checkout gebaut wurde.
    let source = UpdateSource(info: Bundle.main.infoDictionary ?? [:])

    var sourceDirectoryExists: Bool {
        source.map { FileManager.default.fileExists(atPath: $0.directory.path) } ?? false
    }

    /// Prüfen und Aktualisieren laufen nie gleichzeitig.
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?
    @ObservationIgnored private let logger = Logger(subsystem: "local.docky.Docky", category: "update")

    /// Prüft sofort, dann stündlich und nach dem Ruhezustand, falls überfällig.
    func start() {
        guard source != nil, schedule == nil else { return }
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                self?.checkNow()
                try? await Task.sleep(for: .seconds(Updater.checkInterval))
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, Updater.isCheckDue(lastCheck: self.lastCheck, now: Date()) else { return }
                self.checkNow()
            }
        }
    }

    func checkNow() {
        guard activity == .idle, let source, sourceDirectoryExists else { return }
        activity = .checking
        work = Task {
            do {
                isUpdateAvailable = try await Updater(source: source).hasUpdate()
                checkError = nil
                if !isUpdateAvailable { updateFailure = nil }
                lastCheck = Date()
            } catch is CancellationError {
                // Docky wird beendet.
            } catch {
                logger.error("Prüfen: \(String(describing: error), privacy: .public)")
                checkError = error as? UpdateError
                    ?? .commandFailed(.fetching, output: error.localizedDescription)
                lastCheck = Date()
            }
            activity = .idle
        }
    }

    /// Baut den neuen Stand, startet den Helfer für den Tausch und beendet Docky.
    func updateAndRestart() {
        guard activity == .idle, isUpdateAvailable, let source, sourceDirectoryExists else { return }
        activity = .updating(.preflight)
        updateFailure = nil
        checkError = nil
        work = Task {
            do {
                let target = Bundle.main.bundleURL
                let staged = try await Updater(source: source).prepare(target: target) { [weak self] step in
                    await self?.show(step)
                }
                try Task.checkCancellation()
                do {
                    try BundleReplacer.start(
                        waitingFor: ProcessInfo.processInfo.processIdentifier,
                        staged: staged, target: target
                    )
                } catch {
                    fail(.restart(error.localizedDescription))
                    return
                }
                activity = .restarting
                // Aus der Ereignisschleife, nicht aus dieser Aufgabe: Beim Beenden kann eine
                // Rückfrage zum Apple-Dock erscheinen.
                NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
            } catch is CancellationError {
                activity = .idle
            } catch let error as UpdateError {
                fail(.update(error))
            } catch {
                fail(.other(error.localizedDescription))
            }
        }
    }

    /// Beim Beenden: Die laufenden Befehle erhalten sofort ein Signal. Ein schon gestarteter
    /// Helfer ist davon nicht betroffen.
    func cancel() {
        schedule?.cancel()
        work?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
    }

    private func show(_ step: UpdateStep) {
        activity = .updating(step)
    }

    private func fail(_ failure: Failure) {
        logger.error("Aktualisieren: \(String(describing: failure), privacy: .public)")
        updateFailure = failure
        activity = .idle
    }
}
