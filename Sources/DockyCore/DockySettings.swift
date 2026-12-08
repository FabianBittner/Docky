import Foundation

public enum DockPosition: String, Codable, CaseIterable, Sendable {
    case bottom, left, right, top

    /// Die Einträge stehen nebeneinander.
    public var isHorizontal: Bool {
        switch self {
        case .bottom, .top: true
        case .left, .right: false
        }
    }
}

/// Wohin eine Leiste an ihrem Rand rückt. Anfang ist links bzw. oben.
public enum BarAlignment: String, Codable, CaseIterable, Sendable {
    case start, center, end
}

/// Was mit einer Leiste geschieht, deren fester Bildschirm fehlt.
public enum MissingScreenPolicy: String, Codable, CaseIterable, Sendable {
    case hide
    /// Auf den Hauptbildschirm ausweichen.
    case fallback
}

/// Wo laufende Apps erscheinen.
public enum RunningAppsDisplay: String, Codable, CaseIterable, Sendable {
    /// Als eigene Symbole im Dock, angeheftete bekommen einen Punkt.
    case inDock
    /// Gesammelt im Ordner „Aktive Apps“.
    case folder
    case off
}

/// Wie das Dock auftritt.
public enum DockMode: String, Codable, CaseIterable, Sendable {
    /// Blendet sich an seinem Bildschirmrand ein.
    case edge
    /// Steht frei auf dem Bildschirm.
    case floating
    /// Steht am Rand des Apple-Docks, über oder neben ihm, und erscheint mit ihm.
    case appleDock

    /// Steht am Bildschirmrand und wird dort angeordnet.
    public var staysAtEdge: Bool { self != .floating }
}

/// Farbwelt von Dock und Fenstern darüber.
public enum DockTheme: String, Codable, CaseIterable, Sendable {
    case dark
    case light
    /// Folgt Hell und Dunkel von macOS.
    case system
}

/// Was für ganz Docky gilt. Die Einstellungen einer Leiste stehen in `DockBarSettings`.
public struct DockySettings: Codable, Equatable, Sendable {
    public var runningApps: RunningAppsDisplay
    public var appleDock: AppleDockMode
    /// Das schwebende Dock erscheint nur zusammen mit dem ausgeblendeten Apple-Dock.
    public var showWithAppleDock: Bool
    /// Angeheftete Apps des Apple-Docks sind übernommen.
    public var importsAppleDockApps: Bool
    public var theme: DockTheme
    /// Gilt für alle Widgets, wo immer sie gezeigt werden.
    public var widgetDesign: WidgetDesign
    public var clipboard: ClipboardSettings
    public var appearance: AppearanceSettings
    public var pomodoro: PomodoroSettings
    public var wallpaper: WallpaperSettings
    public var launcher: LauncherSettings
    public var notch: NotchSettings
    public var player: PlayerSettings
    /// Blendet alle eingeschalteten Leisten zusammen ein und aus.
    public var allBarsHotKey: HotKey
    public var allBarsHotKeyEnabled: Bool

    /// Ctrl+Option+Cmd+B
    public static let defaultAllBarsHotKey = HotKey(keyCode: 11, modifiers: [.control, .option, .command])

    public init(
        runningApps: RunningAppsDisplay = .inDock,
        appleDock: AppleDockMode = .parallel,
        showWithAppleDock: Bool = false,
        importsAppleDockApps: Bool = false,
        theme: DockTheme = .dark,
        widgetDesign: WidgetDesign = .classic,
        clipboard: ClipboardSettings = ClipboardSettings(),
        appearance: AppearanceSettings = AppearanceSettings(),
        pomodoro: PomodoroSettings = PomodoroSettings(),
        wallpaper: WallpaperSettings = WallpaperSettings(),
        launcher: LauncherSettings = LauncherSettings(),
        notch: NotchSettings = NotchSettings(),
        player: PlayerSettings = PlayerSettings(),
        allBarsHotKey: HotKey = DockySettings.defaultAllBarsHotKey,
        allBarsHotKeyEnabled: Bool = false
    ) {
        self.runningApps = runningApps
        self.appleDock = appleDock
        self.showWithAppleDock = showWithAppleDock
        self.importsAppleDockApps = importsAppleDockApps
        self.theme = theme
        self.widgetDesign = widgetDesign
        self.clipboard = clipboard
        self.appearance = appearance
        self.pomodoro = pomodoro
        self.wallpaper = wallpaper
        self.launcher = launcher
        self.notch = notch
        self.player = player
        self.allBarsHotKey = allBarsHotKey.isValid ? allBarsHotKey : Self.defaultAllBarsHotKey
        self.allBarsHotKeyEnabled = allBarsHotKeyEnabled
    }

    /// Fehlende oder unbrauchbare Felder fallen auf die Defaults zurück.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockySettings()
        self.init(
            runningApps: container.tolerant(.runningApps, defaults.runningApps),
            appleDock: container.tolerant(.appleDock, defaults.appleDock),
            showWithAppleDock: container.tolerant(.showWithAppleDock, defaults.showWithAppleDock),
            importsAppleDockApps: container.tolerant(.importsAppleDockApps, defaults.importsAppleDockApps),
            theme: container.tolerant(.theme, defaults.theme),
            widgetDesign: container.tolerant(.widgetDesign, defaults.widgetDesign),
            clipboard: container.tolerant(.clipboard, defaults.clipboard),
            appearance: container.tolerant(.appearance, defaults.appearance),
            pomodoro: container.tolerant(.pomodoro, defaults.pomodoro),
            wallpaper: container.tolerant(.wallpaper, defaults.wallpaper),
            launcher: container.tolerant(.launcher, defaults.launcher),
            notch: container.tolerant(.notch, defaults.notch),
            player: container.tolerant(.player, defaults.player),
            allBarsHotKey: container.tolerant(.allBarsHotKey, defaults.allBarsHotKey),
            allBarsHotKeyEnabled: container.tolerant(.allBarsHotKeyEnabled, defaults.allBarsHotKeyEnabled)
        )
    }
}
