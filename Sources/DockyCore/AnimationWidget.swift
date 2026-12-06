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
