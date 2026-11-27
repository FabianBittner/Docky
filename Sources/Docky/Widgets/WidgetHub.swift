import DockyCore
import Foundation

/// Die Datenquellen aller Widgets. Gearbeitet wird nur, solange das Dock zu sehen ist.
@MainActor
final class WidgetHub {
    let weather: WeatherService

    init(directory: URL) {
        weather = WeatherService(cacheURL: directory.appending(path: "weather.json"))
    }

    /// Wird bei sichtbarem Dock regelmäßig aufgerufen; jede Quelle entscheidet selbst, ob etwas
    /// zu tun ist.
    func tick(_ widgets: [DockWidget]) {
        weather.refresh(widgets.compactMap {
            if case let .weather(options) = $0 { options.place } else { nil }
        })
    }
}
