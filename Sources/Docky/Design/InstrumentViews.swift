import DockyCore
import SwiftUI

// Die Bausteine der Designsprache „Instrument“. Neue Widgets setzen sich hieraus zusammen.

/// Der dominante Wert eines Widgets mit seiner Beschriftung.
struct ValueReadout: View {
    let value: String
    let label: String
    let tile: CGFloat
    var role = TypeRole.value
    var isSignal = false
    var alignment = HorizontalAlignment.leading

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            InstrumentLabel(label, tile: tile)
            InstrumentDigits(value, tile: tile, role: role, color: isSignal ? .signal : .ink)
        }
    }
}

/// Füllstand aus einzelnen Segmenten; senkrecht füllt er sich von unten.
struct SegmentBar: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let level: Double
    var count = 10
    var axis = Axis.horizontal
    var isSignal = false

    var body: some View {
        let lit = Segments.lit(level: level, count: count)
        GeometryReader { proxy in
            let length = axis == .horizontal ? proxy.size.width : proxy.size.height
            let gap = max(length / CGFloat(max(count, 1)) * 0.28, 0.5)
            let layout = axis == .horizontal
                ? AnyLayout(HStackLayout(spacing: gap)) : AnyLayout(VStackLayout(spacing: gap))
            layout {
                ForEach(0..<max(count, 0), id: \.self) { index in
                    let position = axis == .horizontal ? index : count - 1 - index
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.instrument(position < lit ? (isSignal ? .signal : .ink) : .dimmed))
                }
            }
        }
        .animation(Motion.quick.animation(reducedMotion: reducesMotion), value: lit)
    }
}

/// Raster aus Zellen: Mengen, Tage und Minuten.
struct CellGrid: View {
    struct Cell {
        enum State {
            /// Bleibt leer.
            case blank
            /// Nur Text, etwa ein Wochentag.
            case header
            /// Nur Text, etwa ein Tag im Monat.
            case plain
            case off, on, signal
        }

        var state: State
        var text = ""
    }

    let cells: [Cell]
    let layout: CellLayout
    var square = true
    var fontSize: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            for (index, cell) in cells.enumerated() {
                let frame = layout.frame(index, in: size, square: square)
                let box = frame.insetBy(dx: frame.width * 0.12, dy: frame.height * 0.12)
                let fill: ColorRole? = switch cell.state {
                case .blank, .header, .plain: nil
                case .off: .dimmed
                case .on: .ink
                case .signal: .signal
                }
                if let fill {
                    // Mit Text darf die Fläche die ganze Zelle nutzen.
                    let area = cell.text.isEmpty ? box : frame.insetBy(dx: 0.5, dy: 0)
                    context.fill(
                        Path(roundedRect: area, cornerRadius: min(area.width, area.height) * 0.22),
                        with: .style(.instrument(fill))
                    )
                }
                guard !cell.text.isEmpty else { continue }
                let color: ColorRole = switch cell.state {
                case .signal: .onSignal
                case .header: .secondaryInk
                default: .ink
                }
                context.draw(
                    Text(verbatim: cell.text)
                        .font(InstrumentFont.digits(size: fontSize, weight: cell.state == .signal ? .bold : .medium))
                        .foregroundStyle(.instrument(color)),
                    at: CGPoint(x: frame.midX, y: frame.midY)
                )
            }
        }
    }
}

/// Kursband: senkrechte Balken, jeder von einem unteren bis zu einem oberen Wert (0 bis 1).
struct TickerBand: View {
    let spans: [ClosedRange<Double>]
    var color = ColorRole.ink
    var maxBarWidth = CGFloat.infinity

    init(spans: [ClosedRange<Double>], color: ColorRole = .ink, maxBarWidth: CGFloat = .infinity) {
        self.spans = spans
        self.color = color
        self.maxBarWidth = maxBarWidth
    }

    /// Balken, die alle unten beginnen.
    init(bars: [Double], color: ColorRole = .ink) {
        self.init(spans: bars.map { 0...max($0, 0) }, color: color)
    }

    var body: some View {
        Canvas { context, size in
            guard !spans.isEmpty else { return }
            let slot = size.width / CGFloat(spans.count)
            let width = min(slot * 0.66, maxBarWidth)
            let least = min(1.5, size.height)
            for (index, span) in spans.enumerated() {
                let height = max(CGFloat(span.upperBound - span.lowerBound) * size.height, least)
                let top = min((1 - CGFloat(span.upperBound)) * size.height, size.height - height)
                let bar = CGRect(
                    x: CGFloat(index) * slot + (slot - width) / 2, y: top, width: width, height: height
                )
                // Ohne Wert bleibt nur ein blasser Strich als Grundlinie.
                context.fill(
                    Path(roundedRect: bar, cornerRadius: min(width * 0.25, 1.5)),
                    with: .style(.instrument(span.upperBound > 0 ? color : .dimmed))
                )
            }
        }
    }
}

/// Anzeigetafel: jedes Zeichen auf einer eigenen Klappe.
struct BoardDigits: View {
    let text: String
    /// Maße einer Klappe.
    let card: CGSize
    let fontSize: CGFloat

    var body: some View {
        HStack(spacing: card.width * 0.08) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                Text(verbatim: String(character))
                    .font(InstrumentFont.digits(size: fontSize, weight: .bold))
                    .minimumScaleFactor(0.5)
                    .frame(width: card.width, height: card.height)
                    .background(
                        .instrument(.fill),
                        in: RoundedRectangle(cornerRadius: card.width * 0.18, style: .continuous)
                    )
                    // Der Falz in der Mitte.
                    .overlay {
                        Rectangle().fill(.instrument(.dimmed)).frame(height: max(card.height * 0.025, 0.75))
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
    }
}

/// Zifferblatt: eine Skala aus Strichen mit zwei Zeigern.
struct InstrumentDial: View {
    /// Winkel ab 12 Uhr im Uhrzeigersinn, in Grad.
    let hourAngle: Double
    let minuteAngle: Double
    /// Etwa der Tag des Monats.
    var caption: String?
    let tile: CGFloat

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2
            func point(_ angle: Double, _ distance: CGFloat) -> CGPoint {
                let radians = angle * .pi / 180
                return CGPoint(x: center.x + sin(radians) * distance, y: center.y - cos(radians) * distance)
            }
            func line(_ angle: Double, from: CGFloat, to: CGFloat, width: CGFloat, _ color: ColorRole) {
                var path = Path()
                path.move(to: point(angle, radius * from))
                path.addLine(to: point(angle, radius * to))
                context.stroke(
                    path, with: .style(.instrument(color)),
                    style: StrokeStyle(lineWidth: width, lineCap: .round)
                )
            }
            for tick in 0..<60 {
                let major = tick % 5 == 0
                line(
                    Double(tick) * 6, from: major ? 0.8 : 0.9, to: 0.98,
                    width: radius * (major ? 0.06 : 0.02), major ? .ink : .secondaryInk
                )
            }
            if let caption {
                context.draw(
                    Text(verbatim: caption)
                        .font(InstrumentFont.digits(.label, tile: tile, weight: .bold))
                        .foregroundStyle(.instrument(.secondaryInk)),
                    at: point(180, radius * 0.42)
                )
            }
            line(hourAngle, from: 0, to: 0.5, width: radius * 0.12, .ink)
            line(minuteAngle, from: 0, to: 0.76, width: radius * 0.07, .ink)
            let hub = radius * 0.09
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - hub, y: center.y - hub, width: hub * 2, height: hub * 2)),
                with: .style(.instrument(.ink))
            )
        }
    }
}

/// Matte Taste; eingeschaltet trägt sie die Signalfarbe. Klicks liegen in `DockyCore`.
struct InstrumentKey: View {
    let symbol: String
    var isActive = false
    let width: CGFloat
    let height: CGFloat
    let symbolSize: CGFloat
    /// Höhe der Kachel.
    let tile: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: symbolSize, weight: .semibold))
            .foregroundStyle(.instrument(isActive ? .onSignal : .ink))
            .frame(width: width, height: height)
            .background(
                .instrument(isActive ? .signal : .fill),
                in: RoundedRectangle(cornerRadius: Radius.key(tile), style: .continuous)
            )
    }
}
