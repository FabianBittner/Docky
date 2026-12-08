import CoreGraphics
import Foundation

/// Verteilt die Leisten eines Bildschirms, ohne dass sie sich überlappen.
///
/// Leisten am selben Rand stehen in der Reihenfolge des Dokuments vom Rand nach innen
/// gestapelt, je Leiste eine Reihe. Das Ergebnis hängt nur von der Eingabe ab, nicht davon, welche
/// Leiste gerade zu sehen ist. Bei Konflikten hat die frühere Leiste im Dokument Vorrang.
public enum BarArrangement {
    /// Abstand zwischen zwei Leisten.
    public static let spacing: CGFloat = 8

    public struct Screen: Equatable, Sendable {
        public var frame: CGRect
        public var visible: CGRect
        /// Unterkante von Menüleiste und Kameraaussparung, siehe `DockGeometry.usableTop`.
        public var top: CGFloat

        public init(frame: CGRect, visible: CGRect, top: CGFloat? = nil) {
            self.frame = frame
            self.visible = visible
            self.top = top ?? visible.maxY
        }

        /// Der sichtbare Bereich, nie über `top` hinaus.
        public var belowTop: CGRect {
            CGRect(
                x: visible.minX, y: visible.minY,
                width: visible.width, height: max(min(visible.maxY, top) - visible.minY, 0)
            )
        }
    }

    public struct Item: Equatable, Sendable {
        public var id: UUID
        public var mode: DockMode
        public var position: DockPosition
        public var alignment: BarAlignment
        /// Gewünschte Länge entlang des Rands.
        public var length: CGFloat
        /// So weit lässt sie sich höchstens kürzen.
        public var minLength: CGFloat
        /// Ausdehnung quer zum Rand bei der gewünschten Länge.
        public var thickness: CGFloat
        /// Abstand zum Bildschirmrand.
        public var margin: CGFloat
        /// Platz, den das Apple-Dock am selben Rand braucht.
        public var reserved: CGFloat
        /// Gemerkte Stelle der schwebenden Leiste.
        public var anchor: DockAnchor?

        public init(
            id: UUID, mode: DockMode = .edge, position: DockPosition = .bottom,
            alignment: BarAlignment = .center, length: CGFloat, minLength: CGFloat = 0,
            thickness: CGFloat, margin: CGFloat = 8, reserved: CGFloat = 0, anchor: DockAnchor? = nil
        ) {
            self.id = id
            self.mode = mode
            self.position = position
            self.alignment = alignment
            self.length = length
            self.minLength = min(minLength, length)
            self.thickness = thickness
            self.margin = margin
            self.reserved = reserved
            self.anchor = anchor
        }
    }

    public struct Placement: Equatable, Sendable {
        /// Der zugeteilte Platz.
        public var frame: CGRect
        /// So lang darf die Leiste hier höchstens sein.
        public var maxLength: CGFloat
        public var mode: DockMode
        public var position: DockPosition
        public var alignment: BarAlignment

        public init(
            frame: CGRect, maxLength: CGFloat, mode: DockMode = .edge,
            position: DockPosition = .bottom, alignment: BarAlignment = .center
        ) {
            self.frame = frame
            self.maxLength = maxLength
            self.mode = mode
            self.position = position
            self.alignment = alignment
        }

        /// Der Rahmen eines Fensters, das am Ende etwas kleiner ist als sein Platz: am Rand
        /// anliegend und nach der Ausrichtung gesetzt.
        public func fit(_ size: CGSize) -> CGRect {
            guard size != frame.size else { return frame }
            var origin = CGPoint(
                x: (frame.midX - size.width / 2).rounded(), y: (frame.midY - size.height / 2).rounded()
            )
            if mode.staysAtEdge {
                switch position {
                case .bottom: origin.y = frame.minY
                case .top: origin.y = frame.maxY - size.height
                case .left: origin.x = frame.minX
                case .right: origin.x = frame.maxX - size.width
                }
                switch (alignment, position.isHorizontal) {
                case (.start, true): origin.x = frame.minX
                case (.end, true): origin.x = frame.maxX - size.width
                case (.start, false): origin.y = frame.maxY - size.height
                case (.end, false): origin.y = frame.minY
                case (.center, _): break
                }
            }
            return CGRect(origin: origin, size: size)
        }

        /// Strecke entlang des Rands, auf der die Leiste ausgelöst wird.
        public var triggerSpan: ClosedRange<CGFloat> {
            let tolerance = DockGeometry.keepTolerance
            return position.isHorizontal
                ? frame.minX - tolerance...frame.maxX + tolerance
                : frame.minY - tolerance...frame.maxY + tolerance
        }
    }

    /// - Parameter items: In der Reihenfolge des Dokuments; alle eingeschalteten Leisten, die auf
    ///   diesem Bildschirm erscheinen können, ob sie gerade zu sehen sind oder nicht.
    public static func arrange(_ items: [Item], on screen: Screen) -> [UUID: Placement] {
        var result: [UUID: Placement] = [:]
        let edgeItems = items.filter(\.mode.staysAtEdge)
        // Der Rand der frühesten Leiste wird zuerst belegt.
        var edges: [DockPosition] = []
        for item in edgeItems where !edges.contains(item.position) { edges.append(item.position) }
        for edge in edges {
            // Nur Leisten anderer Ränder sind hier Hindernisse.
            let obstacles = result.values.map(\.frame)
            arrange(
                edgeItems.filter { $0.position == edge }, at: edge, on: screen,
                avoiding: obstacles, isAlone: items.count == 1, into: &result
            )
        }
        for item in items where item.mode == .floating {
            let size = item.position.isHorizontal
                ? CGSize(width: item.length, height: item.thickness)
                : CGSize(width: item.thickness, height: item.length)
            let bounds = item.position == .top ? screen.belowTop : screen.visible
            let wanted = FloatingPlacement.frame(
                size: size, anchor: item.anchor, visible: bounds, position: item.position
            )
            let frame = freeFrame(near: wanted, in: bounds, avoiding: result.values.map(\.frame))
            result[item.id] = Placement(
                frame: frame, maxLength: item.length, mode: .floating,
                position: item.position, alignment: item.alignment
            )
        }
        return result
    }

    /// Die Leisten, die zusammen mit `id` erscheinen: alle am selben Rand, sie eingeschlossen.
    /// Schwebende stehen für sich.
    public static func edgeGroup(of id: UUID, in result: [UUID: Placement]) -> [UUID] {
        guard let own = result[id], own.mode.staysAtEdge else { return result[id] == nil ? [] : [id] }
        return result.filter { $0.value.mode.staysAtEdge && $0.value.position == own.position }
            .map(\.key)
            .sorted { $0.uuidString < $1.uuidString }
    }

    // MARK: - Ränder

    /// Reihe für Reihe vom Rand nach innen.
    private static func arrange(
        _ items: [Item], at edge: DockPosition, on screen: Screen,
        avoiding obstacles: [CGRect], isAlone: Bool, into result: inout [UUID: Placement]
    ) {
        let isHorizontal = edge.isHorizontal
        // Die einzige mittige Leiste bleibt zur Bildschirmmitte ausgerichtet, auch neben einem
        // seitlichen Apple-Dock.
        let horizontal = isAlone && items[0].alignment == .center ? screen.frame : screen.visible
        let along = isHorizontal
            ? (low: horizontal.minX, high: horizontal.maxX)
            : (low: screen.visible.minY, high: min(screen.visible.maxY, screen.frame.maxY))
        // So tief kann eine Reihe höchstens in den Bildschirm reichen.
        let extent = switch edge {
        case .bottom: screen.top - screen.frame.minY
        case .top: screen.top - screen.frame.minY
        case .left, .right: screen.frame.width
        }

        /// Der Streifen quer zum Rand, über die ganze Länge des Bildschirms.
        func band(_ near: CGFloat, _ far: CGFloat) -> CGRect {
            let depth = far - near
            return switch edge {
            case .bottom: CGRect(x: screen.frame.minX, y: screen.frame.minY + near, width: screen.frame.width, height: depth)
            case .top: CGRect(x: screen.frame.minX, y: screen.top - far, width: screen.frame.width, height: depth)
            case .left: CGRect(x: screen.frame.minX + near, y: screen.frame.minY, width: depth, height: screen.frame.height)
            case .right: CGRect(x: screen.frame.maxX - far, y: screen.frame.minY, width: depth, height: screen.frame.height)
            }
        }

        /// Was entlang des Rands neben den Hindernissen in diesem Streifen frei bleibt.
        func free(_ near: CGFloat, _ far: CGFloat) -> (low: CGFloat, high: CGFloat, isRestricted: Bool) {
            var low = along.low, high = along.high, isRestricted = false
            let strip = band(near, far)
            for obstacle in obstacles {
                let overlap = obstacle.intersection(strip)
                guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
                let start = isHorizontal ? obstacle.minX : obstacle.minY
                let end = isHorizontal ? obstacle.maxX : obstacle.maxY
                // Nur zählt, was in die verfügbare Strecke ragt.
                guard end + spacing > low, start - spacing < high else { continue }
                isRestricted = true
                if (start + end) / 2 < (along.low + along.high) / 2 {
                    low = max(low, end + spacing)
                } else {
                    high = min(high, start - spacing)
                }
            }
            return (low, high, isRestricted)
        }

        var queue = items[...]
        // Beginn der Reihe, gemessen vom Rand; `nil` in der ersten, dort zählt jeder eigene Abstand.
        var offset: CGFloat?

        while let first = queue.first {
            func depth(_ row: [Item]) -> (near: CGFloat, far: CGFloat) {
                if let offset { return (offset, offset + (row.map(\.thickness).max() ?? 0)) }
                return (
                    row.map { $0.reserved + $0.margin }.min() ?? 0,
                    row.map { $0.reserved + $0.margin + $0.thickness }.max() ?? 0
                )
            }

            let row = [first]
            var range = free(depth(row).near, depth(row).far)
            if range.high - range.low - insets(row) < first.minLength {
                let near = depth(row).near
                let next = near + first.thickness + spacing
                if next + first.thickness <= extent {
                    offset = next
                    continue
                }
                // Nirgends Platz: ohne Rücksicht auf Hindernisse, aber im Bildschirm.
                range = (along.low, along.high, true)
            }

            place(
                row, offset: offset, range: range, isAlone: isAlone, at: edge, on: screen, into: &result
            )
            offset = depth(row).far + spacing
            queue = queue.dropFirst(row.count)
        }
    }

    /// Abstand zu den Enden des Rands für Leisten am Anfang oder Ende.
    private static func inset(_ row: [Item], _ alignment: BarAlignment) -> CGFloat {
        row.first { $0.alignment == alignment }?.margin ?? 0
    }

    private static func insets(_ row: [Item]) -> CGFloat {
        inset(row, .start) + inset(row, .end)
    }

    private static func place(
        _ row: [Item], offset: CGFloat?, range: (low: CGFloat, high: CGFloat, isRestricted: Bool),
        isAlone: Bool, at edge: DockPosition, on screen: Screen, into result: inout [UUID: Placement]
    ) {
        let isHorizontal = edge.isHorizontal
        let space = max(range.high - range.low, 0)
        let lengths: [UUID: CGFloat]
        // Die einzige Leiste des Bildschirms bleibt mittig so lang, wie sie sein will.
        if isAlone, row[0].alignment == .center {
            lengths = [row[0].id: row[0].length]
        } else {
            lengths = share(space - spacing * CGFloat(row.count - 1) - insets(row), among: row, limit: space)
        }

        func group(_ alignment: BarAlignment) -> (items: [Item], total: CGFloat) {
            let items = row.filter { $0.alignment == alignment }
            let total = items.reduce(0) { $0 + lengths[$1.id]! } + spacing * CGFloat(max(items.count - 1, 0))
            return (items, total)
        }
        let start = group(.start), center = group(.center), end = group(.end)
        // Waagerecht ist links der Anfang, senkrecht oben.
        let lower = isHorizontal ? start : end
        let upper = isHorizontal ? end : start
        let lowerOrigin = range.low + inset(row, isHorizontal ? .start : .end)
        let upperOrigin = range.high - inset(row, isHorizontal ? .end : .start) - upper.total
        let middle = isHorizontal ? screen.frame.midX : screen.visible.midY
        let smallest = lower.items.isEmpty ? range.low : lowerOrigin + lower.total + spacing
        let largest = (upper.items.isEmpty ? range.high : upperOrigin - spacing) - center.total
        let centerOrigin = max(min((middle - center.total / 2).rounded(), largest), smallest)

        for (group, origin) in [(lower, lowerOrigin), (center, centerOrigin), (upper, upperOrigin)] {
            // Eine zu lange Leiste beginnt am Anfang der Strecke.
            var position = max(min(origin, range.high - group.total), range.low)
            var passed: CGFloat = 0
            let first = position
            for item in group.items {
                let length = lengths[item.id]!
                // Senkrecht steht die erste Leiste einer Gruppe oben.
                position = isHorizontal ? first + passed : first + group.total - passed - length
                passed += length + spacing
                let distance = offset ?? item.reserved + item.margin
                var frame = switch edge {
                case .bottom: CGRect(x: position, y: screen.frame.minY + distance, width: length, height: item.thickness)
                case .top: CGRect(x: position, y: screen.top - distance - item.thickness, width: length, height: item.thickness)
                case .left: CGRect(x: screen.frame.minX + distance, y: position, width: item.thickness, height: length)
                case .right: CGRect(x: screen.frame.maxX - distance - item.thickness, y: position, width: item.thickness, height: length)
                }
                // Quer zum Rand nie aus dem Bildschirm oder in die Menüleiste.
                if isHorizontal {
                    frame.origin.y = max(min(frame.minY, screen.top - frame.height), screen.frame.minY)
                } else {
                    frame.origin.x = max(min(frame.minX, screen.frame.maxX - frame.width), screen.frame.minX)
                }
                result[item.id] = Placement(
                    frame: frame, maxLength: length, mode: item.mode, position: edge, alignment: item.alignment
                )
            }
        }
    }

    /// Verteilt `available` auf die Leisten: Kurze behalten ihren Wunsch, lange werden auf eine
    /// gemeinsame Länge gekürzt. Übrige Punkte gehen an die früheren.
    private static func share(_ available: CGFloat, among row: [Item], limit: CGFloat) -> [UUID: CGFloat] {
        func length(_ item: Item, _ level: CGFloat) -> CGFloat {
            max(item.minLength, min(item.length, level))
        }
        var result: [UUID: CGFloat] = [:]
        if row.reduce(0, { $0 + $1.length }) <= available {
            for item in row { result[item.id] = item.length }
            return result
        }
        var low: CGFloat = 0
        var high = (row.map(\.length).max() ?? 0).rounded(.up)
        while high - low > 1 {
            let level = ((low + high) / 2).rounded(.down)
            if row.reduce(0, { $0 + length($1, level) }) <= available { low = level } else { high = level }
        }
        var rest = available - row.reduce(0) { $0 + length($1, low) }
        for item in row {
            var own = length(item, low)
            if rest >= 1, own == low, own < item.length {
                own += 1
                rest -= 1
            }
            // Reicht der Platz nicht einmal für eine Leiste, endet sie an dessen Grenze.
            result[item.id] = min(own, limit)
        }
        return result
    }

    // MARK: - Schwebend

    /// Die freie Stelle, die `wanted` am nächsten liegt. Gibt es keine, bleibt `wanted`.
    private static func freeFrame(near wanted: CGRect, in bounds: CGRect, avoiding obstacles: [CGRect]) -> CGRect {
        func isFree(_ frame: CGRect, _ gap: CGFloat) -> Bool {
            obstacles.allSatisfy {
                let overlap = $0.insetBy(dx: -gap, dy: -gap).intersection(frame)
                return overlap.isNull || overlap.width <= 0 || overlap.height <= 0
            }
        }
        // Mit Abstand, ersatzweise Kante an Kante.
        for gap in [spacing, 0] {
            if isFree(wanted, gap) { return wanted }
            // Die nächste freie Stelle liegt je Richtung am Wunsch, an einem Hindernis oder am Rand.
            let xs = [wanted.minX, bounds.minX, bounds.maxX - wanted.width]
                + obstacles.flatMap { [$0.maxX + gap, $0.minX - gap - wanted.width] }
            let ys = [wanted.minY, bounds.minY, bounds.maxY - wanted.height]
                + obstacles.flatMap { [$0.maxY + gap, $0.minY - gap - wanted.height] }
            let candidates = xs.flatMap { x in ys.map { CGRect(origin: CGPoint(x: x, y: $0), size: wanted.size) } }
                .filter { bounds.contains($0) && isFree($0, gap) }
            func distance(_ frame: CGRect) -> CGFloat {
                let dx = frame.minX - wanted.minX, dy = frame.minY - wanted.minY
                return dx * dx + dy * dy
            }
            if let best = candidates.min(by: {
                (distance($0), $0.minY, $0.minX) < (distance($1), $1.minY, $1.minX)
            }) {
                return best
            }
        }
        return wanted
    }
}
