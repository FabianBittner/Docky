import DockyCore
import Foundation

/// Die Datenquellen aller Widgets. Gearbeitet wird nur, solange das Dock zu sehen ist.
@MainActor
final class WidgetHub {
    let weather: WeatherService
    let transit: TransitService
    let dispatch: DispatchService
    let system = SystemMonitor()
    let music = MusicService()
    let calendar = CalendarService()
    /// Läuft unabhängig davon, ob das Dock zu sehen ist.
    let pomodoro: PomodoroService
    let wallpaper: WallpaperService
    let controls = SystemControls()
    /// Arbeitet unabhängig davon, ob das Dock zu sehen ist.
    let clipboard: ClipboardService

    init(directory: URL) {
        clipboard = ClipboardService(directory: directory.appending(path: "Clipboard"))
        pomodoro = PomodoroService(fileURL: directory.appending(path: "pomodoro.json"))
        wallpaper = WallpaperService(directory: directory)
        weather = WeatherService(cacheURL: directory.appending(path: "weather.json"))
        transit = TransitService(cacheURL: directory.appending(path: "transit.json"))
        dispatch = DispatchService(cacheURL: directory.appending(path: "dispatch.json"))
    }

    /// Wird bei sichtbarem Dock regelmäßig aufgerufen; jede Quelle entscheidet selbst, ob etwas
    /// zu tun ist.
    func tick(_ widgets: [DockWidget]) {
        weather.refresh(widgets.compactMap {
            if case let .weather(options) = $0 { options.place } else { nil }
        })
        transit.refresh(widgets.compactMap {
            if case let .transit(options) = $0 { options.stop } else { nil }
        })
        dispatch.refresh(widgets.flatMap { widget -> [DispatchRepo] in
            if case let .dispatch(options) = widget { options.repos } else { [] }
        })
        widgets.contains { $0.kind == .system } ? system.start() : system.stop()
        var usesMediaKeys = false
        for case let .toolbar(options) in widgets {
            controls.refresh()
            usesMediaKeys = usesMediaKeys || options.actions.contains(where: \.isMedia)
        }
        music.isActive = usesMediaKeys || widgets.contains { $0.kind == .music }
        if music.isActive { music.refresh() }
        if widgets.contains(where: { if case let .calendar(o) = $0 { o.style.needsEvents } else { false } }) {
            calendar.refresh()
        }
    }

    /// Das Dock ist verschwunden.
    func pause() {
        system.stop()
        music.isActive = false
        dispatch.pause()
    }
}
