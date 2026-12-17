import CoreGraphics
import Foundation

public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    case clock, weather, system, music, calendar, pomodoro, gif, wallpaper, toolbar, transit, dispatch, battery, ticker
    case dayCount, note, sky, shortcut
}

/// Ein Widget im Dock samt seinen Einstellungen. Von jeder Art sind beliebig viele möglich.
public enum DockWidget: Equatable, Sendable {
    case clock(ClockOptions)
    case weather(WeatherOptions)
    case system(SystemOptions)
    case music(MusicOptions)
    case calendar(CalendarOptions)
    case pomodoro(PomodoroOptions)
    case gif(GIFOptions)
    /// Die Einstellungen gelten für den ganzen Schreibtisch und liegen in `DockySettings`.
    case wallpaper
    case toolbar(ToolBarOptions)
    case transit(TransitOptions)
    case dispatch(DispatchOptions)
    case battery(BatteryOptions)
    case ticker(TickerOptions)
    case dayCount(DayCountOptions)
    case note(NoteOptions)
    case sky(SkyOptions)
    case shortcut(ShortcutOptions)

    /// Die Optionen in diesem Widget, wenn sie von dieser Art sind.
    public func options<Options>(as type: Options.Type) -> Options? {
        Mirror(reflecting: self).children.first?.value as? Options
    }

    public var kind: WidgetKind {
        switch self {
        case .clock: .clock
        case .weather: .weather
        case .system: .system
        case .music: .music
        case .calendar: .calendar
        case .pomodoro: .pomodoro
        case .gif: .gif
        case .wallpaper: .wallpaper
        case .toolbar: .toolbar
        case .transit: .transit
        case .dispatch: .dispatch
        case .battery: .battery
        case .ticker: .ticker
        case .dayCount: .dayCount
        case .note: .note
        case .sky: .sky
        case .shortcut: .shortcut
        }
    }

    /// Ohne weitere Angaben zeigt das Widget noch nichts.
    public var needsSetup: Bool {
        switch self {
        case let .weather(options): options.place == nil
        case let .gif(options): options.file == nil
        case let .transit(options): options.stop == nil
        case let .dispatch(options): options.repos.isEmpty
        case let .ticker(options): options.assets.isEmpty && !options.showsPortfolio
        case let .dayCount(options): options.day == nil
        case let .note(options): options.isEmpty
        case let .sky(options): options.style.needsPlace && options.place == nil
        case let .shortcut(options): options.name == nil
        default: false
        }
    }

    /// Breite als Vielfaches der Symbolgröße.
    public var widthFactor: CGFloat {
        switch self {
        case let .clock(options): options.style.widthFactor
        case let .weather(options): options.style.widthFactor
        case let .system(options): options.style.widthFactor
        case let .music(options): options.style.widthFactor
        case let .calendar(options): options.style.widthFactor
        case let .pomodoro(options): options.style.widthFactor
        case let .gif(options): options.format.widthFactor
        case .wallpaper: 1
        case let .toolbar(options): options.widthFactor
        case let .transit(options): options.style.widthFactor
        case let .dispatch(options): options.style.widthFactor
        case let .battery(options): options.style.widthFactor
        case let .ticker(options): options.style.widthFactor
        case let .dayCount(options): options.style.widthFactor
        case let .note(options): options.style.widthFactor
        case let .sky(options): options.style.widthFactor
        case .shortcut: WidgetWidth.square
        }
    }
}

extension KeyedDecodingContainer {
    /// Ein fehlendes oder unbrauchbares Feld fällt auf den Default zurück.
    func tolerant<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}
