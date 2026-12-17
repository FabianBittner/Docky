import Foundation

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> Substring {
        hasSuffix(suffix) ? dropLast(suffix.count) : self[...]
    }
}

/// Ein Eintrag im Dock.
public struct DockItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: DockItemKind
    /// Dateiname eines selbst gewählten Symbols im Symbolordner von Docky.
    public var customIcon: String?
    /// Aus dem Apple-Dock übernommen; wird beim Ausschalten der Übernahme wieder entfernt.
    public var isImported: Bool

    public init(
        id: UUID = UUID(), kind: DockItemKind, customIcon: String? = nil, isImported: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.customIcon = customIcon
        self.isImported = isImported
    }

    /// Eintrag für ein App-Bundle, `nil` für alles andere.
    public static func app(at url: URL) -> DockItem? {
        var isDirectory: ObjCBool = false
        guard url.pathExtension.lowercased() == "app",
              FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else { return nil }
        let bundleID = Bundle(url: url)?.bundleIdentifier ?? ""
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return DockItem(kind: .app(bundleID: bundleID, path: String(path.trimmingSuffix("/"))))
    }

    public var isApp: Bool {
        if case .app = kind { true } else { false }
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, bundleID, path, system, widget, customIcon, name, apps, imported, options
    }

    private enum TypeName: String, Codable {
        case app, folder, appFolder, separator, system, widget, file
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        customIcon = try? container.decodeIfPresent(String.self, forKey: .customIcon)
        isImported = (try? container.decodeIfPresent(Bool.self, forKey: .imported)) ?? false
        switch try container.decode(TypeName.self, forKey: .type) {
        case .app:
            kind = .app(
                bundleID: try container.decode(String.self, forKey: .bundleID),
                path: try container.decode(String.self, forKey: .path)
            )
        case .folder:
            kind = .folder(path: try container.decode(String.self, forKey: .path))
        case .appFolder:
            // Wie im Dokument: Ein unlesbarer Eintrag kostet nicht den ganzen Ordner.
            let apps = try container.decode([TolerantDockItem].self, forKey: .apps)
            kind = .appFolder(
                name: try container.decode(String.self, forKey: .name),
                apps: apps.compactMap(\.item).filter(\.isApp)
            )
        case .separator:
            kind = .separator
        case .file:
            kind = .file(path: try container.decode(String.self, forKey: .path))
        case .system:
            kind = .system(try container.decode(SystemItemKind.self, forKey: .system))
        case .widget:
            switch try container.decode(WidgetKind.self, forKey: .widget) {
            case .clock:
                kind = .widget(.clock(container.tolerant(.options, ClockOptions())))
            case .weather:
                kind = .widget(.weather(container.tolerant(.options, WeatherOptions())))
            case .system:
                kind = .widget(.system(container.tolerant(.options, SystemOptions())))
            case .music:
                kind = .widget(.music(container.tolerant(.options, MusicOptions())))
            case .calendar:
                kind = .widget(.calendar(container.tolerant(.options, CalendarOptions())))
            case .pomodoro:
                kind = .widget(.pomodoro(container.tolerant(.options, PomodoroOptions())))
            case .gif:
                kind = .widget(.gif(container.tolerant(.options, GIFOptions())))
            case .wallpaper:
                kind = .widget(.wallpaper)
            case .toolbar:
                kind = .widget(.toolbar(container.tolerant(.options, ToolBarOptions())))
            case .transit:
                kind = .widget(.transit(container.tolerant(.options, TransitOptions())))
            case .dispatch:
                kind = .widget(.dispatch(container.tolerant(.options, DispatchOptions())))
            case .battery:
                kind = .widget(.battery(container.tolerant(.options, BatteryOptions())))
            case .ticker:
                kind = .widget(.ticker(container.tolerant(.options, TickerOptions())))
            case .dayCount:
                kind = .widget(.dayCount(container.tolerant(.options, DayCountOptions())))
            case .note:
                kind = .widget(.note(container.tolerant(.options, NoteOptions())))
            case .sky:
                kind = .widget(.sky(container.tolerant(.options, SkyOptions())))
            case .shortcut:
                kind = .widget(.shortcut(container.tolerant(.options, ShortcutOptions())))
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(customIcon, forKey: .customIcon)
        if isImported { try container.encode(true, forKey: .imported) }
        switch kind {
        case let .app(bundleID, path):
            try container.encode(TypeName.app, forKey: .type)
            try container.encode(bundleID, forKey: .bundleID)
            try container.encode(path, forKey: .path)
        case let .folder(path):
            try container.encode(TypeName.folder, forKey: .type)
            try container.encode(path, forKey: .path)
        case let .appFolder(name, apps):
            try container.encode(TypeName.appFolder, forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encode(apps, forKey: .apps)
        case .separator:
            try container.encode(TypeName.separator, forKey: .type)
        case let .file(path):
            try container.encode(TypeName.file, forKey: .type)
            try container.encode(path, forKey: .path)
        case let .system(system):
            try container.encode(TypeName.system, forKey: .type)
            try container.encode(system, forKey: .system)
        case let .widget(widget):
            try container.encode(TypeName.widget, forKey: .type)
            try container.encode(widget.kind, forKey: .widget)
            switch widget {
            case let .clock(options): try container.encode(options, forKey: .options)
            case let .weather(options): try container.encode(options, forKey: .options)
            case let .system(options): try container.encode(options, forKey: .options)
            case let .music(options): try container.encode(options, forKey: .options)
            case let .calendar(options): try container.encode(options, forKey: .options)
            case let .pomodoro(options): try container.encode(options, forKey: .options)
            case let .gif(options): try container.encode(options, forKey: .options)
            case .wallpaper: break
            case let .toolbar(options): try container.encode(options, forKey: .options)
            case let .transit(options): try container.encode(options, forKey: .options)
            case let .dispatch(options): try container.encode(options, forKey: .options)
            case let .battery(options): try container.encode(options, forKey: .options)
            case let .ticker(options): try container.encode(options, forKey: .options)
            case let .dayCount(options): try container.encode(options, forKey: .options)
            case let .note(options): try container.encode(options, forKey: .options)
            case let .sky(options): try container.encode(options, forKey: .options)
            case let .shortcut(options): try container.encode(options, forKey: .options)
            }
        }
    }
}

public enum DockItemKind: Equatable, Sendable {
    case app(bundleID: String, path: String)
    case folder(path: String)
    /// Selbst zusammengestellter Ordner; enthält nur Apps.
    case appFolder(name: String, apps: [DockItem])
    case separator
    /// Eine einzelne Datei, die beim Anklicken geöffnet wird.
    case file(path: String)
    case system(SystemItemKind)
    case widget(DockWidget)
}

public enum SystemItemKind: String, Codable, CaseIterable, Sendable {
    case trash, downloads, applications, clipboard, launcher
}
