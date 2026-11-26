import CoreGraphics
import Foundation

public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    case clock
}

/// Ein Widget im Dock samt seinen Einstellungen. Von jeder Art sind beliebig viele möglich.
public enum DockWidget: Equatable, Sendable {
    case clock(ClockOptions)

    public var kind: WidgetKind {
        switch self {
        case .clock: .clock
        }
    }

    /// Breite als Vielfaches der Symbolgröße.
    public var widthFactor: CGFloat {
        switch self {
        case let .clock(options): options.style.widthFactor
        }
    }
}

extension KeyedDecodingContainer {
    /// Ein fehlendes oder unbrauchbares Feld fällt auf den Default zurück.
    func tolerant<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}
