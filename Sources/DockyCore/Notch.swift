import CoreGraphics
import Foundation

/// Was die zugeklappte Notch zeigt, wenn nichts Dringenderes ansteht.
public enum NotchIdle: String, Codable, CaseIterable, Sendable {
    case nothing, playback, weather, time
}

public enum NotchBackground: String, Codable, CaseIterable, Sendable {
    case black, glass, image
}

public enum NotchTab: String, CaseIterable, Sendable {
    case home, shelf, clipboard, timer
}

public struct NotchSettings: Codable, Equatable, Sendable {
    public static let widthRange: ClosedRange<Double> = 420...820
    public static let heightRange: ClosedRange<Double> = 150...320

    public var isEnabled: Bool
    /// Beim Darüberfahren aufklappen, sonst erst beim Klick.
    public var opensOnHover: Bool
    public var idle: NotchIdle
    public var background: NotchBackground
    /// Dateiname im Hintergrundordner.
    public var image: String?
    public var width: Double
    public var height: Double
    /// Auf diesen Bildschirmen erscheint nichts.
    public var disabledScreens: Set<String>
    /// Pille auf Bildschirmen ohne Kameraaussparung.
    public var showsIsland: Bool
    public var hidesInFullScreen: Bool
    public var hidesFromCapture: Bool
    /// Widgets, Apps und Ordner auf der Startseite.
    public var items: [DockItem]
    public var weatherPlace: WeatherPlace?
    public var notices = NoticeSettings()

    public static var defaultItems: [DockItem] {
        // Feste Kennung, damit zwei Standardeinstellungen gleich sind.
        [DockItem(
            id: UUID(uuid: (0xD0, 0xC4, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1)),
            kind: .widget(.clock(ClockOptions(style: .standard)))
        )]
    }

    public init(
        isEnabled: Bool = true, opensOnHover: Bool = false, idle: NotchIdle = .playback,
        background: NotchBackground = .black, image: String? = nil, width: Double = 580, height: Double = 190,
        disabledScreens: Set<String> = [], showsIsland: Bool = true, hidesInFullScreen: Bool = true, hidesFromCapture: Bool = false,
        items: [DockItem] = NotchSettings.defaultItems, weatherPlace: WeatherPlace? = nil
    ) {
        func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        self.isEnabled = isEnabled
        self.opensOnHover = opensOnHover
        self.idle = idle
        self.background = background
        self.image = image
        self.width = clamp(width, Self.widthRange)
        self.height = clamp(height, Self.heightRange)
        self.disabledScreens = disabledScreens
        self.showsIsland = showsIsland
        self.hidesInFullScreen = hidesInFullScreen
        self.hidesFromCapture = hidesFromCapture
        self.items = items
        self.weatherPlace = weatherPlace
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NotchSettings()
        let items: [DockItem] = (try? c.decodeIfPresent([TolerantDockItem].self, forKey: .items))
            .flatMap { $0 }?.compactMap(\.item) ?? d.items
        self.init(
            isEnabled: c.tolerant(.isEnabled, d.isEnabled), opensOnHover: c.tolerant(.opensOnHover, d.opensOnHover),
            idle: c.tolerant(.idle, d.idle), background: c.tolerant(.background, d.background),
            image: c.tolerant(.image, nil), width: c.tolerant(.width, d.width),
            height: c.tolerant(.height, d.height), disabledScreens: c.tolerant(.disabledScreens, d.disabledScreens),
            showsIsland: c.tolerant(.showsIsland, d.showsIsland),
            hidesInFullScreen: c.tolerant(.hidesInFullScreen, d.hidesInFullScreen),
            hidesFromCapture: c.tolerant(.hidesFromCapture, d.hidesFromCapture),
            items: items, weatherPlace: c.tolerant(.weatherPlace, nil)
        )
        notices = c.tolerant(.notices, d.notices)
    }
}

/// Lage der Notch auf einem Bildschirm, in AppKit-Koordinaten (y nach oben).
public enum NotchGeometry {
    /// Breite der Flügel links und rechts neben der Aussparung.
    public static let wing: CGFloat = 76

    /// Die Kameraaussparung aus den freien Flächen links und rechts davon; `nil` ohne.
    public static func cutout(screen: CGRect, topInset: CGFloat, leftArea: CGRect?, rightArea: CGRect?) -> CGRect? {
        guard topInset > 0, let leftArea, let rightArea else { return nil }
        let width = screen.width - leftArea.width - rightArea.width
        guard width > 0 else { return nil }
        return CGRect(x: screen.minX + leftArea.width, y: screen.maxY - topInset, width: width, height: topInset)
    }

    /// Für einen Hinweis: etwas breiter und unter die Aussparung verlängert.
    public static func notice(cutout: CGRect) -> CGRect {
        let frame = cutout.insetBy(dx: -wing, dy: 0)
        return CGRect(x: frame.minX, y: frame.minY - 30, width: frame.width, height: frame.height + 30)
    }

    public static func collapsed(cutout: CGRect, showsWings: Bool) -> CGRect {
        showsWings ? cutout.insetBy(dx: -wing, dy: 0) : cutout
    }

    public static func expanded(cutout: CGRect, screen: CGRect, width: CGFloat, height: CGFloat) -> CGRect {
        let width = min(max(width, cutout.width + 40), screen.width)
        let total = cutout.height + height
        let x = min(max(cutout.midX - width / 2, screen.minX), screen.maxX - width)
        // Oben bündig mit der Aussparung bzw. der Pille.
        return CGRect(x: x, y: cutout.maxY - total, width: width, height: total)
    }

    /// Abstand der Pille zum oberen Rand.
    public static let islandGap: CGFloat = 3
    public static let islandWidth: CGFloat = 130

    /// Mindestens so hoch, dass man das Cover darin erkennt; unter einer schmalen Menüleiste ragt
    /// die Pille etwas darüber hinaus.
    public static let islandHeights: ClosedRange<CGFloat> = 36...40

    /// Platz der Pille auf einem Bildschirm ohne Aussparung, angepasst an die Menüleiste.
    public static func island(screen: CGRect, menuBarHeight: CGFloat) -> CGRect {
        let height = min(max(menuBarHeight - 2 * islandGap, islandHeights.lowerBound), islandHeights.upperBound)
        return CGRect(
            x: screen.midX - islandWidth / 2, y: screen.maxY - islandGap - height,
            width: islandWidth, height: height
        )
    }

    /// Wo auf einem Bildschirm etwas erscheint; `nil` für gar nicht.
    public static func placement(
        screenID: String, screen: CGRect, cutout: CGRect?, menuBarHeight: CGFloat, settings: NotchSettings
    ) -> (frame: CGRect, isIsland: Bool)? {
        guard settings.isEnabled, !settings.disabledScreens.contains(screenID) else { return nil }
        if let cutout { return (cutout, false) }
        guard settings.showsIsland else { return nil }
        return (island(screen: screen, menuBarHeight: menuBarHeight), true)
    }
}

/// Erkennt, ob gerade Dateien gezogen werden. Die Zieh-Zwischenablage behält ihren Inhalt nach
/// dem Loslassen; nur eine Änderung seit dem Drücken der Taste ist ein neuer Zug.
public struct FileDragDetector: Equatable, Sendable {
    private var baseline: Int?

    public init() {}

    /// Beim Drücken der Taste, auch wenn das vorige Loslassen nicht ankam.
    public mutating func press(changeCount: Int) {
        baseline = changeCount
    }

    public mutating func isDragging(buttonDown: Bool, changeCount: Int, hasFiles: Bool) -> Bool {
        guard buttonDown, let baseline else {
            baseline = changeCount
            return false
        }
        return changeCount != baseline && hasFiles
    }
}

/// Entscheidet, wann die Notch auf- und zuklappt. Zeiten in Sekunden.
public struct NotchVisibility: Equatable, Sendable {
    public static let openDelay: TimeInterval = 0.12
    public static let closeDelay: TimeInterval = 0.45

    public struct Input: Equatable, Sendable {
        public var overCollapsed: Bool
        public var overExpanded: Bool
        /// Menü offen, Datei wird gezogen, Textfeld aktiv.
        public var isHeld: Bool
        public var opensOnHover: Bool

        public init(overCollapsed: Bool = false, overExpanded: Bool = false, isHeld: Bool = false, opensOnHover: Bool = true) {
            self.overCollapsed = overCollapsed
            self.overExpanded = overExpanded
            self.isHeld = isHeld
            self.opensOnHover = opensOnHover
        }
    }

    public private(set) var isExpanded = false
    /// Wann sich ohne weitere Ereignisse etwas ändert.
    public private(set) var deadline: TimeInterval?

    public init() {}

    public mutating func update(_ input: Input, now: TimeInterval) {
        let wantsChange = isExpanded
            ? !input.overExpanded && !input.isHeld
            : input.overCollapsed && input.opensOnHover
        guard wantsChange else {
            deadline = nil
            return
        }
        let due = deadline ?? now + (isExpanded ? Self.closeDelay : Self.openDelay)
        if now >= due {
            isExpanded.toggle()
            deadline = nil
        } else {
            deadline = due
        }
    }

    public mutating func expand() {
        isExpanded = true
        deadline = nil
    }

    public mutating func collapse() {
        isExpanded = false
        deadline = nil
    }
}
