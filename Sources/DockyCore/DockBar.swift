import Foundation
import os

/// Eine Leiste mit eigenen Einträgen und Einstellungen.
public struct DockBar: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    /// Leer, solange die Leiste keinen eigenen Namen hat.
    public var name: String
    public var items: [DockItem]
    public var settings: DockBarSettings

    public init(
        id: UUID = UUID(),
        name: String = "",
        items: [DockItem] = DockyDocument.defaultItems(),
        settings: DockBarSettings = DockBarSettings()
    ) {
        self.id = id
        self.name = name
        self.items = items
        self.settings = settings
    }

    /// Fehlende Felder fallen auf die Defaults zurück, eine unbrauchbare ID wird ersetzt.
    /// Einzelne unlesbare Einträge (z. B. unbekannter Typ) werden übersprungen.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.tolerant(.id, UUID())
        name = container.tolerant(.name, "")
        if let tolerant = try container.decodeIfPresent([TolerantDockItem].self, forKey: .items) {
            items = tolerant.compactMap(\.item)
        } else {
            items = DockyDocument.defaultItems()
        }
        settings = container.tolerant(.settings, DockBarSettings())
    }
}

/// Die Einstellungen einer einzelnen Leiste. Was für ganz Docky gilt, steht in `DockySettings`.
public struct DockBarSettings: Codable, Equatable, Sendable {
    public static let iconSizeRange: ClosedRange<Double> = 24...128
    public static let defaultIconSize: Double = 56
    public static let maxLengthRange: ClosedRange<Double> = 0.2...1
    public static let bottomMarginRange: ClosedRange<Double> = 0...100

    public var enabled: Bool
    public var position: DockPosition
    /// Symbolgröße in Punkt, immer innerhalb von `iconSizeRange`.
    public var iconSize: Double {
        didSet { iconSize = Self.clamp(iconSize, to: Self.iconSizeRange) }
    }
    /// Größte Länge des Docks als Anteil der Bildschirmbreite.
    public var maxLength: Double {
        didSet { maxLength = Self.clamp(maxLength, to: Self.maxLengthRange) }
    }
    /// Abstand zum Bildschirmrand der Leiste in Punkt.
    public var bottomMargin: Double {
        didSet { bottomMargin = Self.clamp(bottomMargin, to: Self.bottomMarginRange) }
    }
    /// Symbole verkleinern, bis alles passt, statt zu scrollen.
    public var autoFit: Bool
    /// Namen unter den Symbolen.
    public var showLabels: Bool
    public var mode: DockMode
    /// Stelle des schwebenden Docks je Bildschirm.
    public var floatingPositions: [String: DockAnchor]
    /// Bildschirm, auf dem das schwebende Dock zuletzt abgelegt wurde.
    public var floatingScreen: String?
    /// Blendet das Dock ein und aus.
    public var hotKey: HotKey
    /// Fester Bildschirm der Leiste, `nil` wählt ihn automatisch.
    public var screen: String?
    /// Eigenes Aussehen, `nil` übernimmt das globale.
    public var appearance: BarAppearance?
    /// Platz am Rand, nur im Modus „Rand“.
    public var alignment: BarAlignment
    /// Gilt nur mit festem `screen`.
    public var missingScreen: MissingScreenPolicy

    /// `enabled` behält in der Datei seinen bisherigen Namen.
    private enum CodingKeys: String, CodingKey {
        case enabled = "dockEnabled"
        case position, iconSize, maxLength, bottomMargin, autoFit, showLabels, mode
        case floatingPositions, floatingScreen, hotKey, screen, appearance, alignment, missingScreen
    }

    public init(
        enabled: Bool = true,
        position: DockPosition = .bottom,
        iconSize: Double = DockBarSettings.defaultIconSize,
        maxLength: Double = 0.9,
        bottomMargin: Double = 8,
        autoFit: Bool = true,
        hotKey: HotKey = .defaultToggleDock,
        showLabels: Bool = false,
        mode: DockMode = .edge,
        floatingPositions: [String: DockAnchor] = [:],
        floatingScreen: String? = nil,
        screen: String? = nil,
        appearance: BarAppearance? = nil,
        alignment: BarAlignment = .center,
        missingScreen: MissingScreenPolicy = .fallback
    ) {
        self.enabled = enabled
        self.position = position
        self.iconSize = Self.clamp(iconSize, to: Self.iconSizeRange)
        self.maxLength = Self.clamp(maxLength, to: Self.maxLengthRange)
        self.bottomMargin = Self.clamp(bottomMargin, to: Self.bottomMarginRange)
        self.autoFit = autoFit
        self.hotKey = hotKey
        self.showLabels = showLabels
        self.mode = mode
        self.floatingPositions = floatingPositions
        self.floatingScreen = floatingScreen
        self.screen = screen
        self.appearance = appearance
        self.alignment = alignment
        self.missingScreen = missingScreen
    }

    /// Fehlende oder unbrauchbare Felder (z. B. eine unbekannte Position) fallen auf die Defaults zurück.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockBarSettings()
        let hotKey = container.tolerant(.hotKey, defaults.hotKey)
        self.init(
            enabled: container.tolerant(.enabled, defaults.enabled),
            position: container.tolerant(.position, defaults.position),
            iconSize: container.tolerant(.iconSize, defaults.iconSize),
            maxLength: container.tolerant(.maxLength, defaults.maxLength),
            bottomMargin: container.tolerant(.bottomMargin, defaults.bottomMargin),
            autoFit: container.tolerant(.autoFit, defaults.autoFit),
            hotKey: hotKey.isValid ? hotKey : defaults.hotKey,
            showLabels: container.tolerant(.showLabels, defaults.showLabels),
            mode: container.tolerant(.mode, defaults.mode),
            floatingPositions: container.tolerant(.floatingPositions, defaults.floatingPositions),
            floatingScreen: container.tolerant(.floatingScreen, defaults.floatingScreen),
            screen: container.tolerant(.screen, defaults.screen),
            appearance: container.tolerant(.appearance, defaults.appearance),
            alignment: container.tolerant(.alignment, defaults.alignment),
            missingScreen: container.tolerant(.missingScreen, defaults.missingScreen)
        )
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

private let logger = Logger(subsystem: "local.docky.Docky", category: "document")

/// Liest eine Leiste oder gibt sie auf, ohne die übrigen zu verlieren.
struct TolerantDockBar: Decodable {
    let bar: DockBar?

    init(from decoder: any Decoder) {
        do {
            bar = try DockBar(from: decoder)
        } catch {
            logger.warning("Leiste übersprungen: \(String(describing: error), privacy: .public)")
            bar = nil
        }
    }
}
