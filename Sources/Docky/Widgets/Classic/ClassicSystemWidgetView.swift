import DockyCore
import SwiftUI

/// Klassisches Design.
struct ClassicSystemWidgetView: View {
    let options: SystemOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let monitor: SystemMonitor?

    var body: some View {
        // Die Messwerte sind in beiden Designs dieselben.
        let reading = SystemWidgetView(options: options, size: size, monitor: monitor).reading
        Group {
            switch options.style {
            case .value: ring(reading)
            case .graph: graph(reading)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(SystemWidgetView.title(options.metric)): \(reading.value) \(reading.caption)"))
    }

    private static func symbol(_ metric: SystemMetric) -> String {
        switch metric {
        case .cpu: "cpu"
        case .ram: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        case .temperature: "thermometer.medium"
        }
    }

    private var color: Color {
        switch options.metric {
        case .cpu: .cyan
        case .ram: .orange
        case .network: .blue
        case .disk: .yellow
        case .temperature:
            switch monitor?.thermal ?? .nominal {
            case .nominal: .green
            case .fair: .yellow
            case .serious: .orange
            default: .red
            }
        }
    }

    private func text(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }

    private var icon: some View {
        Image(systemName: Self.symbol(options.metric))
            .font(.system(size: size * 0.19, weight: .semibold))
            .foregroundStyle(color)
    }

    @ViewBuilder private func ring(_ reading: SystemWidgetView.Reading) -> some View {
        if let level = reading.level, options.metric != .disk {
            ZStack {
                Circle().stroke(.primary.opacity(0.12), lineWidth: size * 0.075)
                Circle()
                    .trim(from: 0, to: max(level, 0.01))
                    .stroke(color, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    icon
                    text(reading.value, 0.19, .bold)
                }
                .padding(.horizontal, size * 0.08)
            }
            .padding(size * 0.1)
        } else {
            VStack(spacing: size * 0.03) {
                icon
                text(reading.value, options.metric == .network ? 0.15 : 0.2, .bold)
                text(reading.caption, 0.15).opacity(options.metric == .network ? 1 : 0.6)
            }
            .padding(.horizontal, size * 0.06)
        }
    }

    private func graph(_ reading: SystemWidgetView.Reading) -> some View {
        VStack(spacing: size * 0.04) {
            HStack(spacing: size * 0.07) {
                icon
                if options.metric == .network {
                    text(reading.value, 0.15)
                    Spacer(minLength: 0)
                    text(reading.caption, 0.15).opacity(0.8)
                } else {
                    text(SystemWidgetView.title(options.metric), 0.17).opacity(0.7)
                    Spacer(minLength: 0)
                    text(reading.value, 0.19, .bold)
                }
            }
            .padding(.horizontal, size * 0.15)
            .padding(.top, size * 0.13)
            if options.metric == .disk {
                VStack(alignment: .leading, spacing: size * 0.08) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.14))
                            Capsule().fill(color).frame(width: proxy.size.width * (reading.level ?? 0))
                        }
                    }
                    .frame(height: size * 0.1)
                    text(reading.caption, 0.15).opacity(0.6)
                }
                .padding(.horizontal, size * 0.15)
                .frame(maxHeight: .infinity)
            } else {
                ZStack {
                    ForEach(Array(reading.series.enumerated()), id: \.offset) { index, values in
                        let line = index == 0 ? color : .purple
                        Sparkline(values: values, ceiling: reading.ceiling, closed: true)
                            .fill(line.opacity(0.16))
                        Sparkline(values: values, ceiling: reading.ceiling, closed: false)
                            .stroke(line, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    }
                }
            }
        }
    }
}

/// Neue Werte kommen von rechts; solange der Verlauf kurz ist, bleibt links Platz.
private struct Sparkline: Shape {
    let values: [Double]
    let ceiling: Double
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, ceiling > 0 else { return path }
        let step = rect.width / CGFloat(SampleHistory.capacity - 1)
        let start = rect.maxX - step * CGFloat(values.count - 1)
        let points = values.enumerated().map { index, value in
            CGPoint(
                x: max(start + step * CGFloat(index), rect.minX),
                y: rect.maxY - 2 - CGFloat(min(max(value / ceiling, 0), 1)) * (rect.height - 4)
            )
        }
        path.addLines(points)
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
