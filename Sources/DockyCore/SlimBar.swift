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
    /// Abstand der Zunge zum Streifen; 0, beide sind ein Körper.
    public static let cardGap: CGFloat = 0
    /// Rundung der Außenecken des Streifens.
    public static let cornerRadius: CGFloat = 14
    /// Rundung der Außenecken der Zunge.
    public static let tongueRadius: CGFloat = 20
    /// Konkave Rundung, mit der Form und Rand beziehungsweise Streifen und Zunge ineinander übergehen.
    public static let flareRadius: CGFloat = 10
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
        /// Raster der laufenden Apps.
        case apps(columns: Int, rows: Int)
        /// Vorschaubilder der Fenster einer App, nebeneinander; je Eintrag seine Breite.
        case windows(widths: [CGFloat])
    }

    /// Höhe der Fenstervorschauen samt Titelzeile und Abstand zwischen ihnen.
    public static let windowHeight: CGFloat = 138
    public static let windowGap: CGFloat = 12
    /// Breite eines Platzes ohne Vorschau (Hinweis oder „keine Fenster“).
    public static let windowNote: CGFloat = 190

    public static func labelIcon(tile: CGFloat) -> CGFloat { min((tile * 0.6).rounded(), 48) }
    public static let labelGap: CGFloat = 10
    /// Höhe der zwei Zeilen neben oder unter dem Symbol.
    public static let labelHeight: CGFloat = 32

    /// Zelle eines Raster-Eintrags: Symbol mit Namen darunter.
    public static let appCell = CGSize(width: 68, height: 66)
    public static let appCellGap: CGFloat = 4
    public static let maxApps = 20
    public static let appColumns = 5

    /// Spalten und Zeilen für so viele Apps (mindestens eine Zelle, höchstens `maxApps`).
    public static func appGrid(count: Int) -> (columns: Int, rows: Int) {
        let shown = min(max(count, 1), maxApps)
        let columns = min(shown, appColumns)
        return (columns, (shown + columns - 1) / columns)
    }

    /// Größe der Karte entlang und quer zur Leiste.
    public static func card(_ content: Content, tile: CGFloat, isVertical: Bool) -> (along: CGFloat, across: CGFloat) {
        let width: CGFloat, height: CGFloat
        switch content {
        case let .widget(factor):
            width = (tile * factor).rounded()
            height = tile
        case let .apps(columns, rows):
            width = CGFloat(columns) * appCell.width + CGFloat(columns - 1) * appCellGap
            height = CGFloat(rows) * appCell.height + CGFloat(rows - 1) * appCellGap
        case let .windows(widths):
            let total = widths.reduce(0, +) + CGFloat(max(widths.count - 1, 0)) * windowGap
            width = widths.isEmpty ? windowNote : total
            height = windowHeight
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

/// Wo die Karte eines Eintrags aufgeht. Sie steht über dem Streifen, mittig über dem Eintrag;
/// der Streifen und seine Einträge bleiben, wo sie sind. Alle Stellen zählen entlang der Leiste ab
/// dem Anfang des Streifens.
public struct SlimExpansion: Equatable, Sendable {
    public let index: Int?
    /// Die Strecke der Karte.
    public let card: ClosedRange<CGFloat>?
    /// Der Streifen; er wächst nie.
    public let strip: ClosedRange<CGFloat>

    /// - Parameters:
    ///   - length: Länge der Karte.
    ///   - room: Freier Platz bis zum Ende des Bildschirms vor und hinter der Leiste.
    public init(
        layout: DockLayout, index: Int?, length: CGFloat, scrollOffset: CGFloat = 0,
        room: (before: CGFloat, after: CGFloat) = (.infinity, .infinity)
    ) {
        let total = layout.isVertical ? layout.size.height : layout.size.width
        strip = 0...max(total, 0)
        guard let index, layout.frames.indices.contains(index) else {
            self.index = nil
            card = nil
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
        // Im Streifen zählt der Eintrag unter dem Zeiger; er rückt nie zur Seite.
        if across >= -1, across <= thickness, expansion.strip.contains(along) {
            let inside = min(max(along, 0), max(length - 0.5, 0)) + scrollOffset
            let position = min(max(inside, layout.metrics.padding), layout.contentLength - layout.metrics.padding - 0.5)
            if let index = layout.index(at: position), canExpand(index) { return index }
            return expansion.index
        }
        // Darüber hält die Karte den Zeiger fest, auch im Spalt zum Streifen.
        if let card = expansion.card, across > thickness, across <= depth + tolerance,
           along >= card.lowerBound - tolerance, along <= card.upperBound + tolerance {
            return expansion.index
        }
        return nil
    }
}

/// Der Umriss der flachen Leiste: ein Streifen am Rand und darüber, durch einen Spalt getrennt, die
/// Karte. Beides in einer Form, damit Glas und Kante gleich aussehen.
public struct SlimOutline: Equatable, Sendable {
    /// Der Streifen entlang der Leiste.
    public var start, end: CGFloat
    /// Die Karte entlang der Leiste.
    public var cardStart, cardEnd: CGFloat
    /// Äußere Kante der Karte, vom Rand gemessen; bis `thickness + cardGap` heißt: keine Karte.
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

    /// Wo die Karte innen beginnt, vom Rand gemessen.
    public var cardBase: CGFloat { thickness + SlimBar.cardGap }

    /// Außenrundung des Streifens.
    public var corner: CGFloat { min(SlimBar.cornerRadius, thickness / 2, max((end - start) / 2, 0)) }
    /// Wie weit die Form am Bildschirmrand nach außen ausläuft (konkave Rundung).
    public var flare: CGFloat { min(SlimBar.flareRadius, thickness * 0.4) }

    /// - Parameters:
    ///   - position: Der Rand, an dem die Leiste liegt; dort bleibt der Streifen gerade.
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
        /// Rundung um eine Ecke: Kontrollpunkt ist die Ecke selbst.
        func curve(_ along: CGFloat, _ across: CGFloat, to end: CGPoint) {
            path.addQuadCurve(to: end, control: point(along, across))
        }
        let t = thickness, f = flare, r = corner
        let height = depth - t
        let hasCard = height > 0.5 && cardEnd - cardStart > 0.5

        guard hasCard else {
            // Nur der Streifen: aus dem Rand gewachsen, außen rund.
            path.move(to: point(start - f, 0))
            curve(start, 0, to: point(start, f))
            path.addLine(to: point(start, t - r))
            curve(start, t, to: point(start + r, t))
            path.addLine(to: point(end - r, t))
            curve(end, t, to: point(end, t - r))
            path.addLine(to: point(end, f))
            curve(end, 0, to: point(end + f, 0))
            path.closeSubpath()
            return path
        }

        // Zunge und Streifen sind ein Körper; wo sie sich treffen, laufen die Ecken konkav aus.
        let big = min(SlimBar.tongueRadius, height / 2, (cardEnd - cardStart) / 2)
        let fillet = min(SlimBar.flareRadius, height / 2)
        let gapBefore = cardStart - start, gapAfter = end - cardEnd

        // Linke Seite, vom Rand bis zur Außenkante der Zunge.
        if gapBefore <= 0 {
            path.move(to: point(cardStart - f, 0))
            curve(cardStart, 0, to: point(cardStart, f))
        } else {
            let round = min(r, gapBefore / 2), concave = min(fillet, gapBefore / 2)
            path.move(to: point(start - f, 0))
            curve(start, 0, to: point(start, f))
            path.addLine(to: point(start, t - round))
            curve(start, t, to: point(start + round, t))
            path.addLine(to: point(cardStart - concave, t))
            curve(cardStart, t, to: point(cardStart, t + concave))
        }
        path.addLine(to: point(cardStart, depth - big))
        curve(cardStart, depth, to: point(cardStart + big, depth))
        path.addLine(to: point(cardEnd - big, depth))
        curve(cardEnd, depth, to: point(cardEnd, depth - big))
        // Rechte Seite zurück zum Rand.
        if gapAfter <= 0 {
            path.addLine(to: point(cardEnd, f))
            curve(cardEnd, 0, to: point(cardEnd + f, 0))
        } else {
            let round = min(r, gapAfter / 2), concave = min(fillet, gapAfter / 2)
            path.addLine(to: point(cardEnd, t + concave))
            curve(cardEnd, t, to: point(cardEnd + concave, t))
            path.addLine(to: point(end - round, t))
            curve(end, t, to: point(end, t - round))
            path.addLine(to: point(end, f))
            curve(end, 0, to: point(end + f, 0))
        }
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
        case .gif, .toolbar, .shortcut:
            return self
        }
    }
}
