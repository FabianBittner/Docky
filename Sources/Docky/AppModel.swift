import DockyCore
import Foundation
import Observation
import os

/// Hält das Dokument der laufenden App und speichert Änderungen.
@MainActor @Observable
final class AppModel {
    var document: DockyDocument {
        didSet {
            if document != oldValue {
                scheduleSave()
                notify()
            }
        }
    }
    /// Während der Aufnahme eines Kürzels ist das globale Kürzel abgemeldet.
    var recordingHotKey: WritableKeyPath<DockyDocument, HotKey>? {
        didSet { notify() }
    }
    var isRecordingHotKey: Bool { recordingHotKey != nil }
    /// Kein `@State` in der View: Dessen Makro fehlt in den Command Line Tools.
    @ObservationIgnored var hotKeyMonitor: Any?
    /// macOS hat die Anmeldung abgelehnt, meist weil das Kürzel schon vergeben ist.
    var unavailableBarHotKeys: Set<DockBar.ID> = []
    var allBarsHotKeyUnavailable = false
    /// Lage der Leisten auf den Bildschirmen für die Übersicht; nur der `DockManager` setzt sie.
    var barLayout: BarOverview.Input?
    var clipboardHotKeyUnavailable = false
    var launcherHotKeyUnavailable = false
    /// Warum ein gewähltes GIF abgelehnt wurde.
    var gifProblem: String?
    let status: DocumentStatus
    var fileURL: URL { store.fileURL }
    var icons: IconStore {
        IconStore(directory: store.fileURL.deletingLastPathComponent().appending(path: "Icons"))
    }

    /// Ins Dock gelegte GIFs.
    var gifs: IconStore {
        IconStore(directory: store.fileURL.deletingLastPathComponent().appending(path: "GIFs"))
    }

    /// Bilder und Videos hinter dem Launcher.
    var launcherBackgrounds: IconStore {
        IconStore(directory: store.fileURL.deletingLastPathComponent().appending(path: "LauncherBackgrounds"))
    }
    @ObservationIgnored let launcherPlaceSearch = PlaceSearch()
    @ObservationIgnored let stopSearch = StopSearch()
    @ObservationIgnored let gifSearch = GifSearch()
    @ObservationIgnored let dispatchRepoPicker = DispatchRepoPicker()
    @ObservationIgnored let gitHubTokenForm = GitHubTokenForm()
    @ObservationIgnored let tickerEditor = TickerEditorState()
    /// Die gewählte Seite der Einstellungen, damit sich eine bestimmte öffnen lässt.
    var settingsTab = SettingsTab.general
    @ObservationIgnored let notchPlaceSearch = PlaceSearch()
    /// Pegel des Systemtons für Leuchtrand und Player.
    @ObservationIgnored let audioMeter = AudioMeter()
    /// Vom `AppDelegate` gesetzt.
    @ObservationIgnored var showPlayer: () -> Void = {}

    /// Hinweise in der Notch.
    @ObservationIgnored private(set) lazy var notices = NoticeCenter(model: self)

    /// Der Timer der Notch.
    @ObservationIgnored private(set) lazy var countdown = CountdownService(
        fileURL: store.fileURL.deletingLastPathComponent().appending(path: "countdown.json")
    )

    /// Die Ablage der Notch.
    @ObservationIgnored private(set) lazy var shelf = ShelfService(
        fileURL: store.fileURL.deletingLastPathComponent().appending(path: "shelf.json")
    )

    /// Selbst gewählte Hintergrundbilder.
    var backgrounds: IconStore {
        IconStore(directory: store.fileURL.deletingLastPathComponent().appending(path: "Backgrounds"))
    }

    @ObservationIgnored let appearanceState = AppearanceState()
    @ObservationIgnored let dockTabState = DockTabState()
    @ObservationIgnored let loginItem = LoginItem()

    /// Sucht neue Stände und installiert sie auf Wunsch.
    let updates = UpdateService()

    /// Datenquellen der Widgets.
    @ObservationIgnored private(set) lazy var widgets: WidgetHub = {
        let hub = WidgetHub(directory: store.fileURL.deletingLastPathComponent())
        hub.pomodoro.settings = { [weak self] in self?.document.settings.pomodoro ?? PomodoroSettings() }
        hub.dispatch.isConfigured = { [weak self] repo in
            self?.document.bars.contains { bar in
                bar.items.contains {
                    if case let .widget(.dispatch(options)) = $0.kind { options.repos.contains(repo) } else { false }
                }
            } ?? false
        }
        return hub
    }()

    /// Letzter Fehler beim Ändern oder Wiederherstellen des Apple-Docks.
    var appleDockError: String?
    /// Vom `AppDelegate` gesetzt, damit die Einstellungen darauf zugreifen können.
    @ObservationIgnored weak var appleDock: AppleDockController?

    /// Für die AppKit-Teile, die auf Änderungen reagieren müssen. Sie leben so lange wie die App.
    @ObservationIgnored private var observers: [() -> Void] = []

    func observe(_ observer: @escaping () -> Void) {
        observers.append(observer)
    }

    private func notify() {
        observers.forEach { $0() }
    }

    @ObservationIgnored private let store: DocumentStore
    @ObservationIgnored private var pendingSave: Task<Void, Never>?
    @ObservationIgnored private var hasUnsavedChanges = false
    @ObservationIgnored private let logger = Logger(subsystem: "local.docky.Docky", category: "model")

    init(store: DocumentStore = DocumentStore()) {
        self.store = store
        (document, status) = store.load()
        // Neue, wiederhergestellte oder migrierte Dokumente gleich ablegen. So bleiben die neuen
        // IDs erhalten, und der nächste Start sichert nicht noch einmal.
        if status != .ok {
            hasUnsavedChanges = true
            flush()
        }
    }

    /// Schreibt ausstehende Änderungen sofort und synchron.
    func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        guard hasUnsavedChanges, !status.isReadOnly else { return }
        do {
            try store.save(document)
            hasUnsavedChanges = false
        } catch {
            logger.error("Speichern fehlgeschlagen: \(String(describing: error), privacy: .public)")
        }
    }

    /// Entprellt, damit z. B. der Größen-Slider nicht bei jedem Schritt schreibt.
    private func scheduleSave() {
        guard !status.isReadOnly else { return }
        hasUnsavedChanges = true
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }
            self?.flush()
        }
    }
}
