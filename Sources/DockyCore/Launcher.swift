import CoreGraphics
import Foundation

/// Eine Bildschirmecke, die den Launcher öffnet.
public enum ScreenCorner: String, Codable, CaseIterable, Sendable {
    case none, topLeft, topRight, bottomLeft, bottomRight

    /// Koordinaten wie in AppKit, also mit y nach oben.
    public func contains(_ point: CGPoint, screen: CGRect, size: CGFloat) -> Bool {
        let left = point.x >= screen.minX - 0.5 && point.x <= screen.minX + size
        let right = point.x <= screen.maxX + 0.5 && point.x >= screen.maxX - size
        let bottom = point.y >= screen.minY - 0.5 && point.y <= screen.minY + size
        let top = point.y <= screen.maxY + 0.5 && point.y >= screen.maxY - size
        return switch self {
        case .none: false
        case .topLeft: left && top
        case .topRight: right && top
        case .bottomLeft: left && bottom
        case .bottomRight: right && bottom
        }
    }
}

/// Löst einmal beim Erreichen der Ecke aus und erst wieder, nachdem der Zeiger sie verlassen hat.
public struct HotCornerDetector: Sendable {
    public static let size: CGFloat = 3
    public static let rearmDistance: CGFloat = 40
    private var isArmed = true

    public init() {}

    public mutating func update(_ point: CGPoint, corner: ScreenCorner, screens: [CGRect]) -> Bool {
        if screens.contains(where: { corner.contains(point, screen: $0, size: Self.size) }) {
            defer { isArmed = false }
            return isArmed
        }
        if !screens.contains(where: { corner.contains(point, screen: $0, size: Self.rearmDistance) }) {
            isArmed = true
        }
        return false
    }
}

public struct LauncherSettings: Codable, Equatable, Sendable {
    /// ⌘4
    public static let defaultHotKey = HotKey(keyCode: 21, modifiers: [.command])

    public var isEnabled: Bool
    public var hotKeyEnabled: Bool
    public var hotKey: HotKey
    public var corner: ScreenCorner
    /// Zusätzlich durchsuchte Ordner.
    public var extraFolders: [String]
    /// Raster eines geöffneten Ordners, 5×3 bis 8×5.
    public var folderColumns: Int
    public var folderRows: Int

    public var appearance = LauncherAppearance()

    public static let folderColumnsRange = 5...8
    public static let folderRowsRange = 3...5

    public init(
        isEnabled: Bool = true, hotKeyEnabled: Bool = true,
        hotKey: HotKey = LauncherSettings.defaultHotKey, corner: ScreenCorner = .none,
        extraFolders: [String] = [], folderColumns: Int = 6, folderRows: Int = 4
    ) {
        func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }
        self.extraFolders = extraFolders
        self.folderColumns = clamp(folderColumns, Self.folderColumnsRange)
        self.folderRows = clamp(folderRows, Self.folderRowsRange)
        self.isEnabled = isEnabled
        self.hotKeyEnabled = hotKeyEnabled
        self.hotKey = hotKey
        self.corner = corner
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LauncherSettings()
        let hotKey = c.tolerant(.hotKey, d.hotKey)
        self.init(
            isEnabled: c.tolerant(.isEnabled, d.isEnabled),
            hotKeyEnabled: c.tolerant(.hotKeyEnabled, d.hotKeyEnabled),
            hotKey: hotKey.isValid ? hotKey : d.hotKey,
            corner: c.tolerant(.corner, d.corner),
            extraFolders: c.tolerant(.extraFolders, d.extraFolders),
            folderColumns: c.tolerant(.folderColumns, d.folderColumns),
            folderRows: c.tolerant(.folderRows, d.folderRows)
        )
        appearance = c.tolerant(.appearance, d.appearance)
    }

    /// Das Kürzel, das gerade angemeldet sein soll.
    public var activeHotKey: HotKey? { isEnabled && hotKeyEnabled ? hotKey : nil }
}
