import Foundation

/// Farben und Widgets in einem Schritt.
public struct Preset: Equatable, Identifiable, Sendable {
    public let id: String
    public let theme: DockTheme
    public let appearance: AppearanceSettings
    public let widgets: [DockWidget]

    public init(id: String, theme: DockTheme, appearance: AppearanceSettings, widgets: [DockWidget]) {
        self.id = id
        self.theme = theme
        self.appearance = appearance
        self.widgets = widgets
    }

    private static func colored(_ id: String) -> AppearanceSettings {
        var settings = DockySettings()
        if let palette = ColorPalette.builtIn.first(where: { $0.id == id }) { settings.apply(palette) }
        return settings.appearance
    }

    public static let builtIn: [Preset] = [
        Preset(
            id: "classic", theme: .dark, appearance: AppearanceSettings(),
            widgets: [.clock(ClockOptions(style: .standard)), .weather(WeatherOptions(style: .compact))]
        ),
        Preset(
            id: "focus", theme: .dark, appearance: colored("ink"),
            widgets: [.clock(ClockOptions(style: .flip))]
        ),
        Preset(
            id: "monitor", theme: .dark, appearance: colored("lagoon"),
            widgets: [
                .system(SystemOptions(metric: .cpu, style: .graph)),
                .system(SystemOptions(metric: .ram, style: .graph)),
                .system(SystemOptions(metric: .network, style: .graph)),
            ]
        ),
        Preset(
            id: "evening", theme: .dark, appearance: colored("plum"),
            widgets: [.music(MusicOptions(style: .vinyl)), .clock(ClockOptions(style: .analog))]
        ),
        Preset(
            id: "daylight", theme: .light, appearance: colored("sand"),
            widgets: [.weather(WeatherOptions(style: .forecast)), .clock(ClockOptions(style: .minimal))]
        ),
    ]
}

/// Worauf etwas wirkt: alle Leisten oder eine bestimmte.
public enum BarTarget: Hashable, Codable, Sendable {
    case all
    case bar(DockBar.ID)
}

extension DockBar {
    /// Ersetzt die Widgets. Angeheftete Einträge, Trennstriche und Systemelemente bleiben;
    /// die neuen Widgets stehen dort, wo bisher das erste stand, sonst am Ende.
    mutating func replaceWidgets(with widgets: [DockWidget]) {
        func isWidget(_ item: DockItem) -> Bool {
            if case .widget = item.kind { true } else { false }
        }
        // Der gewählte Ort soll nicht verloren gehen.
        let place = items.lazy.compactMap { item -> WeatherPlace? in
            if case let .widget(.weather(options)) = item.kind { options.place } else { nil }
        }.first
        let position = items.firstIndex(where: isWidget) ?? items.endIndex
        items.removeAll(where: isWidget)
        let new = widgets.map { widget -> DockItem in
            if case var .weather(options) = widget, options.place == nil {
                options.place = place
                return DockItem(kind: .widget(.weather(options)))
            }
            return DockItem(kind: .widget(widget))
        }
        items.insert(contentsOf: new, at: min(position, items.endIndex))
    }
}

extension DockyDocument {
    /// Ersetzt Farben und Widgets. Für alle Leisten gelten die Farben global und eigenes Aussehen
    /// entfällt; für eine einzelne bekommt nur sie ein eigenes Aussehen.
    public mutating func apply(_ preset: Preset, to target: BarTarget = .all) {
        switch target {
        case .all:
            settings.theme = preset.theme
            settings.appearance = preset.appearance
            for index in bars.indices {
                bars[index].settings.appearance = nil
                bars[index].replaceWidgets(with: preset.widgets)
            }
        case let .bar(id):
            guard let index = bars.firstIndex(where: { $0.id == id }) else { return }
            bars[index].settings.appearance = BarAppearance(theme: preset.theme, dock: preset.appearance.dock)
            bars[index].replaceWidgets(with: preset.widgets)
        }
    }
}
