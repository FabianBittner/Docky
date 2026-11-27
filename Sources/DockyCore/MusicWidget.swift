import CoreGraphics
import Foundation

public enum MusicStyle: String, Codable, CaseIterable, Sendable {
    case compact, player, cover, wideCover, vinyl

    public var widthFactor: CGFloat {
        switch self {
        case .cover: 1
        case .compact, .wideCover, .vinyl: 2
        case .player: 3
        }
    }
}

public struct MusicOptions: Codable, Equatable, Sendable {
    public var style: MusicStyle

    public init(style: MusicStyle = .player) {
        self.style = style
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(style: c.tolerant(.style, MusicOptions().style))
    }
}

/// Wo im Musik-Widget was liegt, in Vielfachen der Kachelhöhe, Ursprung oben links.
public enum MusicWidgetGeometry {
    /// Fortschrittsbalken des Players.
    public static let progress = CGRect(x: 1.08, y: 0.78, width: 1.74, height: 0.06)
    /// Zurück, Play/Pause und Vor, solange der Zeiger auf dem Player steht.
    public static let buttons: [CGRect] = [0, 1, 2].map {
        CGRect(x: 1.1 + CGFloat($0) * 0.58, y: 0.12, width: 0.54, height: 0.52)
    }
    /// Greiffläche um den schmalen Balken.
    static let seekArea = progress.insetBy(dx: -0.05, dy: -0.12)

    /// Was ein Klick an `point` bewirkt. `duration` 0 heißt, es lässt sich nicht springen.
    public static func command(
        at point: CGPoint, style: MusicStyle, duration: TimeInterval
    ) -> MusicCommand? {
        // Die kleinen Stile haben nur eine Funktion.
        guard style == .player else { return .playPause }
        if let index = buttons.firstIndex(where: { $0.contains(point) }) {
            return [.previous, .playPause, .next][index]
        }
        if duration > 0, seekArea.contains(point) {
            let fraction = (point.x - progress.minX) / progress.width
            return .seek(duration * Double(min(max(fraction, 0), 1)))
        }
        return nil
    }

    /// „3:07“ oder „1:02:03“.
    public static func timeText(_ seconds: TimeInterval) -> String {
        let total = Int(max(seconds, 0))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
