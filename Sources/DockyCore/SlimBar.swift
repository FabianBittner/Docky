import CoreGraphics
import Foundation

/// Wie eine Leiste aussieht.
public enum BarStyle: String, Codable, CaseIterable, Sendable {
    /// Kacheln in voller Größe.
    case tiles
    /// Ein schmaler Streifen direkt am Rand; der Eintrag unter dem Zeiger wölbt sich als Karte heraus.
    case slim
}

/// Maße der flachen Leiste. „Entlang“ heißt wie bei `DockLayout` in Laufrichtung, „quer“ vom
/// Bildschirmrand nach innen.
public enum SlimBar {
    public static let thicknessRange: ClosedRange<Double> = 12...48
    public static let defaultThickness: Double = 30
    /// So groß wird die Kachel eines Widgets auf der Karte.
    public static let tileRange: ClosedRange<Double> = 56...112
    /// Rand zwischen Karte und Inhalt.
    public static let cardPadding: CGFloat = 8
    /// Darunter ist ein Symbol nicht mehr zu erkennen; dann stehen dort nur Striche.
    public static let smallestIcon: CGFloat = 13
    /// So lange muss der Zeiger über dem Streifen stehen, bevor sich die erste Karte öffnet.
    public static let openDelay: TimeInterval = 0.06
    /// So lange bleibt die Karte nach dem Verlassen stehen.
    public static let closeDelay: TimeInterval = 0.18

    public static func tile(iconSize: Double) -> CGFloat {
        CGFloat(min(max(iconSize, tileRange.lowerBound), tileRange.upperBound))
    }

    public static func metrics(thickness: CGFloat) -> DockLayout.Metrics {
        let inset = min((thickness * 0.14).rounded(), 5)
        let icon = thickness - 2 * inset
        // Auch ein sehr schmaler Streifen soll sich noch treffen lassen.
        return DockLayout.Metrics(
            padding: 8, inset: inset, spacing: max(8, 26 - icon), separatorWidth: 5,
            minimumIcon: min(14, icon)
        )
    }

    /// Das Innere einer Karte.
    public enum Content: Equatable, Sendable {
        /// Ein Widget mit dieser Breite als Vielfachem der Kachel.
        case widget(widthFactor: CGFloat)
        /// Symbol mit Namen; `textWidth` ist die Breite der längeren Zeile.
        case label(textWidth: CGFloat)
    }

    public static func labelIcon(tile: CGFloat) -> CGFloat { min((tile * 0.6).rounded(), 48) }
    public static let labelGap: CGFloat = 10
    /// Höhe der zwei Zeilen neben oder unter dem Symbol.
    public static let labelHeight: CGFloat = 32

    /// Größe der Karte entlang und quer zur Leiste.
    public static func card(_ content: Content, tile: CGFloat, isVertical: Bool) -> (along: CGFloat, across: CGFloat) {
        let width: CGFloat, height: CGFloat
        switch content {
        case let .widget(factor):
            width = (tile * factor).rounded()
            height = tile
        case let .label(text):
            let icon = labelIcon(tile: tile)
            if isVertical {
                width = icon + labelGap + text.rounded(.up) + 6
                height = max(icon, labelHeight)
            } else {
                width = max(icon, text.rounded(.up) + 8)
                height = icon + 2 + labelHeight
            }
        }
        let size = CGSize(width: width + 2 * cardPadding, height: height + 2 * cardPadding)
        return isVertical ? (size.height, size.width) : (size.width, size.height)
    }
}

/// Wie sich die flache Leiste um die Karte eines Eintrags öffnet. Alle Stellen zählen entlang der
/// Leiste ab dem Anfang des ruhenden Streifens.
public struct SlimExpansion: Equatable, Sendable {
    public let index: Int?
    /// Die Strecke der Karte.
    public let card: ClosedRange<CGFloat>?
    /// Der Streifen; mit Karte wächst er an beiden Enden.
    public let strip: ClosedRange<CGFloat>
    private let before: CGFloat
    private let after: CGFloat

    /// - Parameters:
    ///   - length: Länge der Karte.
    ///   - room: Freier Platz bis zum Ende des Bildschirms vor und hinter der Leiste.
    public init(
        layout: DockLayout, index: Int?, length: CGFloat, scrollOffset: CGFloat = 0,
        room: (before: CGFloat, after: CGFloat) = (.infinity, .infinity)
    ) {
        let total = layout.isVertical ? layout.size.height : layout.size.width
        guard let index, layout.frames.indices.contains(index) else {
            self.index = nil
            card = nil
            strip = 0...max(total, 0)
            before = 0
            after = 0
            return
        }
        let frame = layout.along(layout.frames[index])
        // Beim Scrollen kann der Eintrag halb verdeckt sein.
        let low = min(max(frame.minX - scrollOffset, 0), total)
        let high = min(max(frame.maxX - scrollOffset, low), total)
        let length = max(length, high - low)
        let first = -max(room.before, 0), last = total + max(room.after, 0)
        let start = max(min(((low + high) / 2 - length / 2).rounded(), last - length), first)
        self.index = index
        card = start...(start + length)
        before = min(start - low, 0)
        after = max(start + length - high, 0)
        strip = max(before, first)...max(min(total + after, last), start + length)
    }

    /// Um so viel rückt ein Eintrag zur Seite.
    public func shift(of other: Int) -> CGFloat {
        guard let index else { return 0 }
        return other < index ? before : other > index ? after : 0
    }
}

/// Welcher Eintrag der flachen Leiste unter dem Zeiger geöffnet ist.
public enum SlimHover {
    /// - Parameters:
    ///   - along: Zeiger ab dem Anfang des ruhenden Streifens.
    ///   - across: Abstand des Zeigers vom Rand, an dem die Leiste liegt.
    ///   - depth: Tiefe der offenen Karte.
    ///   - canExpand: Trennstriche öffnen sich nicht.
    public static func target(
        along: CGFloat, across: CGFloat, layout: DockLayout, expansion: SlimExpansion,
        depth: CGFloat, scrollOffset: CGFloat = 0, canExpand: (Int) -> Bool
    ) -> Int? {
        let thickness = layout.isVertical ? layout.size.width : layout.size.height
        let length = layout.isVertical ? layout.size.height : layout.size.width
        let tolerance: CGFloat = 4
        // Im Streifen zählt die ruhende Lage: So wandert die Karte ohne Verzögerung mit. Die Karte
        // eines Eintrags umfasst immer dessen ruhende Stelle, der Zeiger bleibt also darüber.
        if across >= -1, across <= thickness, expansion.strip.contains(along) {
            let inside = min(max(along, 0), max(length - 0.5, 0)) + scrollOffset
            let position = min(max(inside, layout.metrics.padding), layout.contentLength - layout.metrics.padding - 0.5)
            if let index = layout.index(at: position), canExpand(index) { return index }
            return expansion.index
        }
        // Weiter innen hält die Karte den Zeiger fest, damit man sie bedienen kann.
        if let card = expansion.card, across >= -1, across <= depth + tolerance,
           along >= card.lowerBound - tolerance, along <= card.upperBound + tolerance {
            return expansion.index
        }
        return nil
    }
}

/// Der Umriss der flachen Leiste: ein Streifen am Rand, aus dem sich an einer Stelle eine Karte
/// wölbt. Alles in einem Zug, damit Glas und Kante nahtlos bleiben.
public struct SlimOutline: Equatable, Sendable {
    /// Der Streifen entlang der Leiste.
    public var start, end: CGFloat
    /// Die Karte entlang der Leiste.
    public var cardStart, cardEnd: CGFloat
    /// Tiefe der Karte; nicht größer als `thickness` heißt: keine Karte.
    public var depth: CGFloat
    public var thickness: CGFloat

    public init(
        start: CGFloat, end: CGFloat, cardStart: CGFloat, cardEnd: CGFloat, depth: CGFloat, thickness: CGFloat
    ) {
        self.start = start
        self.end = end
        self.cardStart = cardStart
        self.cardEnd = cardEnd
        self.depth = depth
        self.thickness = thickness
    }

    /// - Parameters:
    ///   - position: Der Rand, an dem die Leiste liegt; dort bleibt die Form gerade.
    ///   - size: Fläche, in der gezeichnet wird; die Leiste liegt an deren Rand `position`.
    public func path(position: DockPosition, in size: CGSize) -> CGPath {
        let path = CGMutablePath()
        guard end > start, thickness > 0 else { return path }
        func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            switch position {
            case .left: CGPoint(x: across, y: along)
            case .right: CGPoint(x: size.width - across, y: along)
            case .top: CGPoint(x: along, y: across)
            case .bottom: CGPoint(x: along, y: size.height - across)
            }
        }
        func corner(_ along: CGFloat, _ across: CGFloat, to end: CGPoint) {
            path.addQuadCurve(to: end, control: point(along, across))
        }
        let rise = depth - thickness
        let low = max(cardStart, start), high = min(cardEnd, end)
        // Steht die Karte fast am Ende, bliebe daneben nur ein Absatz: Der Streifen endet dann mit
        // ihr. Der Übergang ist fließend, damit beim Gleiten nichts springt.
        func absorbed(_ gap: CGFloat) -> CGFloat { min(max((gap - 10) * 2, 0), gap) }
        var start = start, end = end
        if rise > 0.5, high > low {
            let share = min(rise / 20, 1)
            start += (low - start - absorbed(low - start)) * share
            end -= (end - high - absorbed(end - high)) * share
        }
        path.move(to: point(start, 0))
        guard rise > 0.5, high > low else {
            let round = min(thickness * 0.5, (end - start) / 2)
            path.addLine(to: point(start, thickness - round))
            corner(start, thickness, to: point(start + round, thickness))
            path.addLine(to: point(end - round, thickness))
            corner(end, thickness, to: point(end, thickness - round))
            path.addLine(to: point(end, 0))
            path.closeSubpath()
            return path
        }
        let outer = min(20, rise * 0.6, (high - low) / 2)
        /// Kehle zwischen Streifen und Karte und Rundung am Streifenende, je nach Platz dazwischen.
        func shoulder(_ gap: CGFloat) -> (fillet: CGFloat, round: CGFloat) {
            let fillet = min(12, rise * 0.4, gap * 0.55)
            return (fillet, min(thickness * 0.5, gap - fillet))
        }
        let left = shoulder(low - start), right = shoulder(end - high)
        if low - start > 0.5 {
            path.addLine(to: point(start, thickness - left.round))
            corner(start, thickness, to: point(start + left.round, thickness))
            path.addLine(to: point(low - left.fillet, thickness))
            corner(low, thickness, to: point(low, thickness + left.fillet))
        }
        path.addLine(to: point(low, depth - outer))
        corner(low, depth, to: point(low + outer, depth))
        path.addLine(to: point(high - outer, depth))
        corner(high, depth, to: point(high, depth - outer))
        if end - high > 0.5 {
            path.addLine(to: point(high, thickness + right.fillet))
            corner(high, thickness, to: point(high + right.fillet, thickness))
            path.addLine(to: point(end - right.round, thickness))
            corner(end, thickness, to: point(end, thickness - right.round))
        }
        path.addLine(to: point(end, 0))
        path.closeSubpath()
        return path
    }
}

extension DockWidget {
    /// Die ausführliche Fassung für die Karte der flachen Leiste. Was mehr zeigt, aber erst eine
    /// Berechtigung bräuchte, bleibt, wie es eingestellt ist.
    public var detailed: DockWidget {
        switch self {
        case var .clock(options):
            if options.style == .compact || options.style == .minimal { options.style = .standard }
            return .clock(options)
        case var .weather(options):
            if options.style == .compact { options.style = .forecast }
            return .weather(options)
        case var .system(options):
            options.style = .graph
            return .system(options)
        case var .music(options):
            if options.style == .compact || options.style == .cover { options.style = .player }
            return .music(options)
        case var .calendar(options):
            if options.style == .date { options.style = .month }
            return .calendar(options)
        case var .pomodoro(options):
            options.style = .controls
            return .pomodoro(options)
        case var .transit(options):
            options.style = .wide
            return .transit(options)
        case var .dispatch(options):
            options.style = .wide
            return .dispatch(options)
        case var .battery(options):
            options.style = .wide
            return .battery(options)
        case var .ticker(options):
            options.style = .wide
            return .ticker(options)
        case var .dayCount(options):
            options.style = .wide
            return .dayCount(options)
        case var .note(options):
            options.style = .wide
            return .note(options)
        case var .sky(options):
            // Ohne Ort bleibt es beim Mond.
            if options.place != nil { options.style = .both }
            return .sky(options)
        case .gif, .wallpaper, .toolbar, .shortcut:
            return self
        }
    }
}
