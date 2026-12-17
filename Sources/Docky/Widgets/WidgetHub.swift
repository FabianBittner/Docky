import DockyCore
import Foundation

/// Die Datenquellen aller Widgets. Gearbeitet wird nur, solange jemand zusieht.
@MainActor
final class WidgetHub {
    let weather: WeatherService
    let transit: TransitService
    let ticker: TickerService
    let dispatch: DispatchService
    let system = SystemMonitor()
    let music = MusicService()
    let calendar = CalendarService()
    /// Läuft unabhängig davon, ob das Dock zu sehen ist.
    let pomodoro: PomodoroService
    let wallpaper: WallpaperService
    let controls = SystemControls()
    let battery = BatteryService()
    let shortcuts = ShortcutService()
    /// Arbeitet unabhängig davon, ob das Dock zu sehen ist.
    let clipboard: ClipboardService

    init(directory: URL) {
        clipboard = ClipboardService(directory: directory.appending(path: "Clipboard"))
        pomodoro = PomodoroService(fileURL: directory.appending(path: "pomodoro.json"))
        wallpaper = WallpaperService(directory: directory)
        weather = WeatherService(cacheURL: directory.appending(path: "weather.json"))
        transit = TransitService(cacheURL: directory.appending(path: "transit.json"))
        ticker = TickerService(cacheURL: directory.appending(path: "ticker.json"))
        dispatch = DispatchService(cacheURL: directory.appending(path: "dispatch.json"))
    }

    /// Was Leisten, Launcher und Notch gerade zeigen.
    private var demand = WidgetDemand()

    /// Wird bei sichtbarer Oberfläche regelmäßig aufgerufen; jede Quelle entscheidet selbst, ob
    /// etwas zu tun ist. Eine leere Liste meldet den Verbraucher ab.
    func tick(_ own: [DockWidget], consumer: WidgetDemand.Consumer) {
        demand.set(own, for: consumer)
        let widgets = demand.widgets
        weather.refresh(widgets.compactMap {
            if case let .weather(options) = $0 { options.place } else { nil }
        })
        transit.refresh(widgets.compactMap {
            if case let .transit(options) = $0 { options.stop } else { nil }
        })
        let tickers = widgets.compactMap { widget -> TickerOptions? in
            if case let .ticker(options) = widget { options } else { nil }
        }
        // Nur sichtbare Leisten fragen das Depot ab, nicht Launcher oder Notch.
        let portfolio = Set(demand.barWidgets.compactMap { widget -> TickerCurrency? in
            if case let .ticker(options) = widget, options.showsPortfolio { options.currency } else { nil }
        })
        if tickers.isEmpty { ticker.pause() } else { ticker.refresh(tickers, portfolio: portfolio) }
        if widgets.contains(where: { $0.kind == .toolbar }) { controls.refresh() }
        battery.tick(widgets)
        activate(widgets)
        if music.isActive { music.refresh() }
        // Auch Stile ohne Termine zeigen sie beim Darüberfahren. Gefragt wird hier nie.
        if widgets.contains(where: { $0.kind == .calendar }) {
            calendar.refresh()
        }
    }

    /// Die Oberfläche ist verschwunden. Was andere noch zeigen, läuft weiter.
    func pause(consumer: WidgetDemand.Consumer) {
        demand.remove(consumer)
        activate(demand.widgets)
    }

    /// Schaltet, was dauerhaft läuft.
    private func activate(_ widgets: [DockWidget]) {
        widgets.contains { $0.kind == .system } ? system.start() : system.stop()
        music.isActive = widgets.contains { widget in
            if case let .toolbar(options) = widget { return options.actions.contains(where: \.isMedia) }
            return widget.kind == .music
        }
        // Abgefragt wird nur für sichtbare Leisten, nicht für Launcher oder Notch.
        let repos = demand.barWidgets.flatMap { widget -> [DispatchRepo] in
            if case let .dispatch(options) = widget { options.repos } else { [] }
        }
        repos.isEmpty ? dispatch.pause() : dispatch.refresh(repos)
        if !widgets.contains(where: { $0.kind == .battery }) { battery.pause() }
        if !widgets.contains(where: { $0.kind == .ticker }) { ticker.pause() }
        let showsPortfolio = demand.barWidgets.contains { widget in
            if case let .ticker(options) = widget { options.showsPortfolio } else { false }
        }
        if !showsPortfolio { ticker.pausePortfolio() }
    }
}
