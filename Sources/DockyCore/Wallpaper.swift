import CoreGraphics
import Foundation

public enum WallpaperKind: String, Codable, CaseIterable, Sendable {
    /// Leuchtende Verläufe.
    case glow
    /// Ein eigenes Bild in Ringen.
    case ring
}

public enum GlowSet: String, Codable, CaseIterable, Sendable {
    case bright, abstract
}

public struct WallpaperSettings: Codable, Equatable, Sendable {
    public static let brightnessRange: ClosedRange<Double> = 0.2...1.2
    public static let ringRange: ClosedRange<Double> = 0.2...0.9

    public var isActive: Bool
    public var kind: WallpaperKind
    public var set: GlowSet
    public var design: Int
    public var brightness: Double
    /// Die Helligkeit folgt stündlich der Tageszeit.
    public var autoBrightness: Bool
    /// Stärke der Körnung, 0 bis 1.
    public var grain: Double
    /// Dateiname des Ringbilds im Wallpaper-Ordner.
    public var ringImage: String?
    /// Durchmesser des äußersten Rings als Anteil der Bildschirmhöhe.
    public var ringSize: Double

    public init(
        isActive: Bool = false, kind: WallpaperKind = .glow, set: GlowSet = .bright, design: Int = 0,
        brightness: Double = 1, autoBrightness: Bool = false, grain: Double = 0.25,
        ringImage: String? = nil, ringSize: Double = 0.55
    ) {
        func clamp(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        self.isActive = isActive
        self.kind = kind
        self.set = set
        self.design = max(0, design)
        self.brightness = clamp(brightness, Self.brightnessRange)
        self.autoBrightness = autoBrightness
        self.grain = clamp(grain, 0...1)
        self.ringImage = ringImage
        self.ringSize = clamp(ringSize, Self.ringRange)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WallpaperSettings()
        self.init(
            isActive: c.tolerant(.isActive, d.isActive), kind: c.tolerant(.kind, d.kind),
            set: c.tolerant(.set, d.set), design: c.tolerant(.design, d.design),
            brightness: c.tolerant(.brightness, d.brightness),
            autoBrightness: c.tolerant(.autoBrightness, d.autoBrightness),
            grain: c.tolerant(.grain, d.grain), ringImage: c.tolerant(.ringImage, nil),
            ringSize: c.tolerant(.ringSize, d.ringSize)
        )
    }

    /// Die Helligkeit zur Stunde: nachts gut halb so hell wie mittags.
    public func effectiveBrightness(hour: Int) -> Double {
        guard autoBrightness else { return brightness }
        let curve = (1 - cos(Double(hour - 1) / 24 * 2 * .pi)) / 2
        return min(max(brightness * (0.55 + 0.45 * curve), Self.brightnessRange.lowerBound), Self.brightnessRange.upperBound)
    }
}

/// Ein Verlauf: Grundfarbe und weiche Lichtflecken.
public struct GlowDesign: Equatable, Sendable {
    public struct Spot: Equatable, Sendable {
        /// Lage und Radius als Anteil von Breite, Höhe und längerer Seite.
        public let x, y, radius: Double
        public let color: RGBA
    }

    public let base: RGBA
    public let spots: [Spot]

    private static func design(_ base: Int, _ spots: [(Double, Double, Double, Int)]) -> GlowDesign {
        GlowDesign(base: RGBA(hex: base), spots: spots.map { Spot(x: $0.0, y: $0.1, radius: $0.2, color: RGBA(hex: $0.3)) })
    }

    public static func designs(_ set: GlowSet) -> [GlowDesign] {
        switch set {
        case .bright:
            [
                design(0xFCE7D6, [(0.15, 0.2, 0.55, 0xFF9A76), (0.85, 0.3, 0.5, 0xFFD66B), (0.5, 0.95, 0.6, 0xB4A0FF)]),
                design(0xDFF3F2, [(0.2, 0.8, 0.55, 0x5ED3C6), (0.75, 0.15, 0.55, 0x7DB7FF), (0.95, 0.85, 0.4, 0xC3F584)]),
                design(0xF6E3F4, [(0.1, 0.7, 0.5, 0xF48FD0), (0.65, 0.4, 0.45, 0x9D8CFF), (0.9, 0.9, 0.5, 0xFFB38A)]),
                design(0xE8EEF9, [(0.3, 0.2, 0.6, 0x9CC2FF), (0.8, 0.75, 0.55, 0xFFC2D1)]),
            ]
        case .abstract:
            [
                design(0x0B0F24, [(0.2, 0.3, 0.45, 0x3B2FBF), (0.75, 0.7, 0.5, 0x0E9AA7), (0.9, 0.1, 0.3, 0xD6336C)]),
                design(0x130A12, [(0.5, 0.55, 0.45, 0xB3261E), (0.15, 0.85, 0.4, 0xF08C00), (0.85, 0.2, 0.4, 0x5F3DC4)]),
                design(0x04140F, [(0.25, 0.6, 0.55, 0x087F5B), (0.7, 0.3, 0.45, 0x1C7ED6), (0.55, 0.95, 0.35, 0x94D82D)]),
                design(0x08080A, [(0.8, 0.8, 0.5, 0x495057), (0.2, 0.2, 0.45, 0x364FC7), (0.5, 0.5, 0.2, 0xADB5BD)]),
            ]
        }
    }

    public static func design(_ settings: WallpaperSettings) -> GlowDesign {
        let all = designs(settings.set)
        return all[settings.design % all.count]
    }
}

/// Was von einem Bildschirm vor der ersten Änderung galt.
public struct DesktopImage: Codable, Equatable, Sendable {
    public var path: String
    public var scaling: Int?
    public var allowsClipping: Bool?

    public init(path: String, scaling: Int? = nil, allowsClipping: Bool? = nil) {
        self.path = path
        self.scaling = scaling
        self.allowsClipping = allowsClipping
    }
}

/// Zugang zu den Schreibtischbildern; in Tests ersetzt.
@MainActor public protocol DesktopImages {
    var screens: [String] { get }
    func current(screen: String) -> DesktopImage?
    func set(_ image: DesktopImage, screen: String) throws
}

/// Ändert Schreibtischbilder nur, wenn das Original gesichert ist, und stellt es wieder her.
@MainActor public struct WallpaperManager {
    private let desktop: any DesktopImages
    private let backupURL: URL
    /// Hier liegen Dockys eigene Bilder; sie gelten nie als Original.
    private let ownDirectory: URL

    public enum Failure: Error, Equatable { case unreadableBackup, originalUnknown }

    public init(desktop: any DesktopImages, backupURL: URL, ownDirectory: URL) {
        self.desktop = desktop
        self.backupURL = backupURL
        self.ownDirectory = ownDirectory
    }

    public var hasBackup: Bool { FileManager.default.fileExists(atPath: backupURL.path) }

    public func backup() throws -> [String: DesktopImage] {
        guard hasBackup else { return [:] }
        guard let data = try? Data(contentsOf: backupURL),
              let backup = try? JSONDecoder().decode([String: DesktopImage].self, from: data)
        else { throw Failure.unreadableBackup }
        return backup
    }

    private func isOwn(_ path: String) -> Bool {
        URL(filePath: path).standardizedFileURL.path.hasPrefix(ownDirectory.standardizedFileURL.path + "/")
    }

    private func save(_ backup: [String: DesktopImage]) throws {
        if backup.isEmpty {
            if hasBackup { try FileManager.default.removeItem(at: backupURL) }
            return
        }
        try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(backup).write(to: backupURL, options: .atomic)
    }

    public func apply(_ image: DesktopImage, screen: String) throws {
        var saved = try backup()
        if saved[screen] == nil {
            guard let original = desktop.current(screen: screen), !isOwn(original.path) else {
                throw Failure.originalUnknown
            }
            saved[screen] = original
            try save(saved)
        }
        try desktop.set(image, screen: screen)
    }

    /// Stellt alle angeschlossenen Bildschirme wieder her; die übrigen bleiben gemerkt.
    public func restore() throws {
        var saved = try backup()
        var firstError: (any Error)?
        for screen in desktop.screens {
            guard let original = saved[screen] else { continue }
            do {
                try desktop.set(original, screen: screen)
                saved[screen] = nil
            } catch {
                firstError = firstError ?? error
            }
        }
        try save(saved)
        if let firstError { throw firstError }
    }
}
