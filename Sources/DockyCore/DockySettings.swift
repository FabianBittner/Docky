import Foundation

public enum DockPosition: String, Codable, CaseIterable, Sendable {
    case bottom, left, right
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
    /// Blendet sich am unteren Bildschirmrand ein.
    case edge
    /// Steht frei auf dem Bildschirm.
    case floating
}

/// Farbwelt von Dock und Fenstern darüber.
public enum DockTheme: String, Codable, CaseIterable, Sendable {
    case dark
    case light
    /// Folgt Hell und Dunkel von macOS.
    case system
}

public struct DockySettings: Codable, Equatable, Sendable {
    public static let iconSizeRange: ClosedRange<Double> = 24...128
    public static let defaultIconSize: Double = 56
    public static let maxLengthRange: ClosedRange<Double> = 0.2...1
    public static let bottomMarginRange: ClosedRange<Double> = 0...100

    public var dockEnabled: Bool
    public var position: DockPosition
    /// Symbolgröße in Punkt, immer innerhalb von `iconSizeRange`.
    public var iconSize: Double {
        didSet { iconSize = Self.clamp(iconSize, to: Self.iconSizeRange) }
    }
    /// Größte Länge des Docks als Anteil der Bildschirmbreite.
    public var maxLength: Double {
        didSet { maxLength = Self.clamp(maxLength, to: Self.maxLengthRange) }
    }
    /// Abstand zum unteren Bildschirmrand in Punkt.
    public var bottomMargin: Double {
        didSet { bottomMargin = Self.clamp(bottomMargin, to: Self.bottomMarginRange) }
    }
    /// Symbole verkleinern, bis alles passt, statt zu scrollen.
    public var autoFit: Bool
    public var runningApps: RunningAppsDisplay
    /// Namen unter den Symbolen.
    public var showLabels: Bool
    public var mode: DockMode
    /// Stelle des schwebenden Docks je Bildschirm.
    public var floatingPositions: [String: DockAnchor]
    /// Bildschirm, auf dem das schwebende Dock zuletzt abgelegt wurde.
    public var floatingScreen: String?
    public var appleDock: AppleDockMode
    /// Das schwebende Dock erscheint nur zusammen mit dem ausgeblendeten Apple-Dock.
    public var showWithAppleDock: Bool
    /// Angeheftete Apps des Apple-Docks sind übernommen.
    public var importsAppleDockApps: Bool
    /// Blendet das Dock ein und aus.
    public var hotKey: HotKey
    public var theme: DockTheme
    public var clipboard: ClipboardSettings
    public var appearance: AppearanceSettings
    public var pomodoro: PomodoroSettings
    public var wallpaper: WallpaperSettings
    public var launcher: LauncherSettings
    public var notch: NotchSettings
    public var player: PlayerSettings

    public init(
        dockEnabled: Bool = true,
        position: DockPosition = .bottom,
        iconSize: Double = DockySettings.defaultIconSize,
        maxLength: Double = 0.9,
        bottomMargin: Double = 8,
        autoFit: Bool = true,
        hotKey: HotKey = .defaultToggleDock,
        runningApps: RunningAppsDisplay = .inDock,
        showLabels: Bool = false,
        mode: DockMode = .edge,
        floatingPositions: [String: DockAnchor] = [:],
        floatingScreen: String? = nil,
        appleDock: AppleDockMode = .parallel,
        showWithAppleDock: Bool = false,
        importsAppleDockApps: Bool = false,
        theme: DockTheme = .dark,
        clipboard: ClipboardSettings = ClipboardSettings(),
        appearance: AppearanceSettings = AppearanceSettings(),
        pomodoro: PomodoroSettings = PomodoroSettings(),
        wallpaper: WallpaperSettings = WallpaperSettings(),
        launcher: LauncherSettings = LauncherSettings(),
        notch: NotchSettings = NotchSettings(),
        player: PlayerSettings = PlayerSettings()
    ) {
        self.dockEnabled = dockEnabled
        self.position = position
        self.iconSize = Self.clamp(iconSize, to: Self.iconSizeRange)
        self.maxLength = Self.clamp(maxLength, to: Self.maxLengthRange)
        self.bottomMargin = Self.clamp(bottomMargin, to: Self.bottomMarginRange)
        self.autoFit = autoFit
        self.hotKey = hotKey
        self.runningApps = runningApps
        self.showLabels = showLabels
        self.mode = mode
        self.floatingPositions = floatingPositions
        self.floatingScreen = floatingScreen
        self.appleDock = appleDock
        self.showWithAppleDock = showWithAppleDock
        self.importsAppleDockApps = importsAppleDockApps
        self.theme = theme
        self.clipboard = clipboard
        self.appearance = appearance
        self.pomodoro = pomodoro
        self.wallpaper = wallpaper
        self.launcher = launcher
        self.notch = notch
        self.player = player
    }

    /// Fehlende oder unbrauchbare Felder (z. B. eine unbekannte Position) fallen auf die Defaults zurück.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockySettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let hotKey = value(.hotKey, defaults.hotKey)
        self.init(
            dockEnabled: value(.dockEnabled, defaults.dockEnabled),
            position: value(.position, defaults.position),
            iconSize: value(.iconSize, defaults.iconSize),
            maxLength: value(.maxLength, defaults.maxLength),
            bottomMargin: value(.bottomMargin, defaults.bottomMargin),
            autoFit: value(.autoFit, defaults.autoFit),
            hotKey: hotKey.isValid ? hotKey : defaults.hotKey,
            runningApps: value(.runningApps, defaults.runningApps),
            showLabels: value(.showLabels, defaults.showLabels),
            mode: value(.mode, defaults.mode),
            floatingPositions: value(.floatingPositions, defaults.floatingPositions),
            floatingScreen: value(.floatingScreen, defaults.floatingScreen),
            appleDock: value(.appleDock, defaults.appleDock),
            showWithAppleDock: value(.showWithAppleDock, defaults.showWithAppleDock),
            importsAppleDockApps: value(.importsAppleDockApps, defaults.importsAppleDockApps),
            theme: value(.theme, defaults.theme),
            clipboard: value(.clipboard, defaults.clipboard),
            appearance: value(.appearance, defaults.appearance),
            pomodoro: value(.pomodoro, defaults.pomodoro),
            wallpaper: value(.wallpaper, defaults.wallpaper),
            launcher: value(.launcher, defaults.launcher),
            notch: value(.notch, defaults.notch),
            player: value(.player, defaults.player)
        )
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
