import CoreGraphics
import Foundation

public enum GIFFormat: String, Codable, CaseIterable, Sendable {
    case square, wide

    /// Das frühere Format „panorama“ ist heute das breite.
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        if value == "panorama" {
            self = .wide
        } else if let format = GIFFormat(rawValue: value) {
            self = format
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: value))
        }
    }

    public var widthFactor: CGFloat { self == .square ? WidgetWidth.square : WidgetWidth.wide }
}

public struct GIFOptions: Codable, Equatable, Sendable {
    public var format: GIFFormat
    /// Dateiname im GIF-Ordner von Docky.
    public var file: String?
    /// Ausschnitt: 0 links bzw. oben, 1 rechts bzw. unten.
    public var focusX: Double { didSet { focusX = Self.unit(focusX) } }
    public var focusY: Double { didSet { focusY = Self.unit(focusY) } }

    private static func unit(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 0.5 }

    public init(format: GIFFormat = .square, file: String? = nil, focusX: Double = 0.5, focusY: Double = 0.5) {
        self.format = format
        self.file = file
        self.focusX = Self.unit(focusX)
        self.focusY = Self.unit(focusY)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            format: c.tolerant(.format, .square), file: c.tolerant(.file, nil),
            focusX: c.tolerant(.focusX, 0.5), focusY: c.tolerant(.focusY, 0.5)
        )
    }

    /// Lage des skalierten Bilds in einer Kachel, die es ganz ausfüllt.
    public func imageFrame(image: CGSize, tile: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: tile) }
        let scale = max(tile.width / image.width, tile.height / image.height)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(
            x: -(size.width - tile.width) * focusX, y: -(size.height - tile.height) * focusY,
            width: size.width, height: size.height
        )
    }
}

/// Grenzen, damit ein GIF weder Speicher noch Prozessor belastet.
public enum GIFLimits {
    public static let maxBytes = 15 * 1024 * 1024
    public static let maxPixels = 1920 * 1080
    public static let maxFrames = 300
    /// Größe, auf die Einzelbilder beim Laden verkleinert werden.
    public static let decodedPixels = 360

    public enum Violation: Error, Equatable, Sendable {
        case fileTooLarge, resolutionTooHigh, tooManyFrames, unreadable
    }

    public static func check(bytes: Int, width: Int, height: Int, frames: Int) -> Violation? {
        if bytes > maxBytes { return .fileTooLarge }
        if width <= 0 || height <= 0 || frames <= 0 { return .unreadable }
        // Ohne Überlauf bei unsinnigen Angaben.
        if width > maxPixels / height { return .resolutionTooHigh }
        if frames > maxFrames { return .tooManyFrames }
        return nil
    }
}

/// Wählt aus Bildlaufzeiten das Bild zu einem Zeitpunkt.
public struct FrameTimeline: Equatable, Sendable {
    /// Ende jedes Bilds ab Beginn des Durchlaufs.
    private let ends: [Double]

    public init(delays: [Double]) {
        var total = 0.0
        // Browser behandeln fehlende oder winzige Zeiten als 0,1 s.
        ends = delays.map { delay in
            total += delay < 0.02 ? 0.1 : delay
            return total
        }
    }

    public var duration: Double { ends.last ?? 0 }
    public var count: Int { ends.count }

    public func index(at time: Double) -> Int {
        guard duration > 0 else { return 0 }
        var position = time.truncatingRemainder(dividingBy: duration)
        if position < 0 { position += duration }
        var low = 0, high = ends.count - 1
        while low < high {
            let middle = (low + high) / 2
            if ends[middle] <= position { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Kürzeste Bildzeit, aber nie schneller als 20 Bilder je Sekunde.
    public var interval: Double {
        let delays = ends.enumerated().map { $0.element - ($0.offset == 0 ? 0 : ends[$0.offset - 1]) }
        return max(delays.min() ?? 0.1, 0.05)
    }
}

public enum CatColor: String, Codable, CaseIterable, Sendable {
    case ginger, black, white, grey, brown
    /// Fell und Zeichnung.
    public var fur: RGBA {
        switch self {
        case .ginger: RGBA(hex: 0xF29B38)
        case .black: RGBA(hex: 0x3A3A42)
        case .white: RGBA(hex: 0xF2EFEA)
        case .grey: RGBA(hex: 0x9AA0AA)
        case .brown: RGBA(hex: 0x8B5E3C)
        }
    }
    public var shade: RGBA {
        let hsl = fur.hsl
        return RGBA(hue: hsl.hue, saturation: hsl.saturation, lightness: self == .black ? hsl.lightness + 0.18 : hsl.lightness - 0.17)
    }
}

public enum CatPose: String, Codable, CaseIterable, Sendable {
    case sitting, sleeping, walking
}

public struct CatOptions: Codable, Equatable, Sendable {
    public var color: CatColor
    public var pose: CatPose

    public init(color: CatColor = .ginger, pose: CatPose = .sitting) {
        self.color = color
        self.pose = pose
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(color: c.tolerant(.color, .ginger), pose: c.tolerant(.pose, .sitting))
    }

    public var widthFactor: CGFloat { pose == .walking ? WidgetWidth.wide : WidgetWidth.square }
}

/// Bewegung einer Katze zu einem Zeitpunkt; alle Werte folgen nur aus der Zeit.
public struct CatMotion: Equatable, Sendable {
    /// −1 bis 1.
    public let tail: Double
    public let eyesClosed: Bool
    /// 0 bis 1, Atmen.
    public let breath: Double
    /// Ort beim Laufen von 0 (links) bis 1 und Blickrichtung.
    public let walk: Double
    public let facesLeft: Bool
    /// Beinstellung beim Laufen, −1 bis 1.
    public let step: Double

    public init(time: Double, pose: CatPose) {
        tail = sin(time * (pose == .sleeping ? 0.8 : 2.2))
        let blink = time.truncatingRemainder(dividingBy: 4.3)
        eyesClosed = pose == .sleeping || (blink >= 0 && blink < 0.18)
        breath = (sin(time * (pose == .sleeping ? 1.6 : 2.6)) + 1) / 2
        let round = time.truncatingRemainder(dividingBy: 12) / 12
        let phase = round < 0 ? round + 1 : round
        walk = phase < 0.5 ? phase * 2 : (1 - phase) * 2
        facesLeft = phase >= 0.5
        step = sin(time * 9)
    }
}
