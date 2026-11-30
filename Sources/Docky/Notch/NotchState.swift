import AppKit
import DockyCore
import Observation

/// Zustand einer Notch; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class NotchState {
    @ObservationIgnored let model: AppModel
    var isExpanded = false
    /// Höhe und Breite der Aussparung.
    var cutout = CGSize(width: 190, height: 32)
    var tab = NotchTab.home
    /// Freistehende Pille statt Aussparung.
    var isIsland = false
    /// Dateien werden über die Notch gezogen.
    var isDraggingFiles = false

    /// Unter diesem Namen meldet die Notch ihren Widget-Bedarf.
    @ObservationIgnored let consumer: WidgetDemand.Consumer

    /// Ohne Bildschirm nur zum Bearbeiten, etwa in den Einstellungen.
    init(model: AppModel, screenID: String = "") {
        self.model = model
        consumer = .notch(screenID)
    }

    var settings: NotchSettings { model.document.settings.notch }

    /// Seiten, die gerade etwas zu zeigen haben.
    var tabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .home: true
            case .shelf: !model.shelf.shelf.entries.isEmpty
            case .clipboard:
                model.document.settings.clipboard.isEnabled || !model.widgets.clipboard.history.entries.isEmpty
            case .timer: true
            }
        }
    }

    var currentTab: NotchTab { tabs.contains(tab) ? tab : .home }

    /// Fortschritt, der die Ruheanzeige verdrängt.
    var activeTimer: (remaining: TimeInterval, progress: Double, isPomodoro: Bool, isFinished: Bool)? {
        let countdown = model.countdown
        if countdown.countdown.isActive || countdown.isFinished {
            return (countdown.remaining, countdown.progress, false, countdown.isFinished)
        }
        let pomodoro = model.widgets.pomodoro
        if pomodoro.session.isActive {
            return (pomodoro.remaining, pomodoro.progress, true, false)
        }
        return nil
    }

    /// Öffnet den Vollbild-Player.
    @ObservationIgnored var showPlayer: (() -> Void)?

    /// Welche Unterkunft beim Ziehen gerade hervorgehoben ist.
    var highlightedZone: String?

    /// Ob die Flügel neben der Aussparung etwas anzeigen.
    var showsWings: Bool {
        if activeTimer != nil { return true }
        return switch settings.idle {
        case .nothing: false
        case .playback: model.widgets.music.current?.isPlaying == true
        case .weather: settings.weatherPlace.flatMap { model.widgets.weather.report(for: $0) } != nil
        case .time: true
        }
    }

    var widgets: [DockWidget] {
        settings.items.compactMap {
            if case let .widget(widget) = $0.kind { widget } else { nil }
        }
    }

    /// Hält die Datenquellen aktuell.
    func refresh() {
        let music = model.widgets.music
        if settings.idle == .weather, let place = settings.weatherPlace {
            model.widgets.weather.refresh([place])
        }
        // Eine leere Liste meldet ab.
        if isExpanded { model.widgets.tick(widgets, consumer: consumer) }
        if settings.idle == .playback || isExpanded { music.refresh() }
    }

    /// Die Widgets sind nicht mehr zu sehen.
    func releaseWidgets() {
        model.widgets.pause(consumer: consumer)
    }

    /// Hängt Apps und Ordner an die Startseite.
    func pin(_ urls: [URL]) {
        var items = settings.items
        for url in urls {
            let path = url.path(percentEncoded: false)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            let item = DockItem.app(at: url)
                ?? DockItem(kind: isDirectory.boolValue ? .folder(path: path) : .file(path: path))
            if !items.contains(where: { $0.kind == item.kind }) { items.append(item) }
        }
        model.document.settings.notch.items = items
    }

    func unpin(_ id: DockItem.ID) {
        model.document.settings.notch.items.removeAll { $0.id == id }
    }
}
