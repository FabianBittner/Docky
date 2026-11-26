import Foundation

public enum DockPosition: String, Codable, CaseIterable, Sendable {
    case bottom, left, right
}

public struct DockySettings: Codable, Equatable, Sendable {
    public static let iconSizeRange: ClosedRange<Double> = 24...128
    public static let defaultIconSize: Double = 48

    public var dockEnabled: Bool
    public var position: DockPosition
    /// Symbolgröße in Punkt, immer innerhalb von `iconSizeRange`.
    public var iconSize: Double {
        didSet { iconSize = Self.clamp(iconSize) }
    }
    /// Blendet das Dock ein und aus.
    public var hotKey: HotKey

    public init(
        dockEnabled: Bool = true,
        position: DockPosition = .bottom,
        iconSize: Double = DockySettings.defaultIconSize,
        hotKey: HotKey = .defaultToggleDock
    ) {
        self.dockEnabled = dockEnabled
        self.position = position
        self.iconSize = Self.clamp(iconSize)
        self.hotKey = hotKey
    }

    /// Fehlende oder unbrauchbare Felder (z. B. eine unbekannte Position) fallen auf die Defaults zurück.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = DockySettings()
        let hotKey = (try? container.decodeIfPresent(HotKey.self, forKey: .hotKey)) ?? nil
        self.init(
            dockEnabled: (try? container.decodeIfPresent(Bool.self, forKey: .dockEnabled))
                ?? defaults.dockEnabled,
            position: (try? container.decodeIfPresent(DockPosition.self, forKey: .position))
                ?? defaults.position,
            iconSize: (try? container.decodeIfPresent(Double.self, forKey: .iconSize))
                ?? defaults.iconSize,
            hotKey: hotKey.flatMap { $0.isValid ? $0 : nil } ?? defaults.hotKey
        )
    }

    private static func clamp(_ size: Double) -> Double {
        min(max(size, iconSizeRange.lowerBound), iconSizeRange.upperBound)
    }
}
