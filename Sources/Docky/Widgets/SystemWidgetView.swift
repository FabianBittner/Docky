import DockyCore
import SwiftUI

struct SystemWidgetView: View {
    let options: SystemOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let monitor: SystemMonitor?

    private struct Reading {
        /// Füllstand für den Ring, `nil` beim Netz.
        var level: Double?
        var value: String
        var caption: String
        var series: [[Double]]
        /// Obergrenze der Grafik.
        var ceiling: Double
    }

    var body: some View {
        let reading = reading
        Group {
            switch options.style {
            case .value: ring(reading)
            case .graph: graph(reading)
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(Self.title(options.metric)): \(reading.value) \(reading.caption)"))
    }

    nonisolated static func title(_ metric: SystemMetric) -> String {
        let key = "system." + metric.rawValue
        return String(localized: String.LocalizationValue(key), bundle: .docky)
    }

    static func symbol(_ metric: SystemMetric) -> String {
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

    private var reading: Reading {
        let sample = (0..<40).map { 0.35 + 0.2 * sin(Double($0) / 3) + 0.08 * sin(Double($0)) }
        func percent(_ history: SampleHistory?, preview: Double) -> Reading {
            let level = history.map { $0.values.last ?? 0 } ?? preview
            return Reading(
                level: level, value: "\(Int((level * 100).rounded())) %", caption: "",
                series: [history?.values ?? sample], ceiling: 1
            )
        }
        switch options.metric {
        case .cpu:
            return percent(monitor?.cpu, preview: 0.27)
        case .ram:
            return percent(monitor?.ram, preview: 0.64)
        case .network:
            let down = monitor.map { $0.down.values.last ?? 0 } ?? 992_000
            let up = monitor.map { $0.up.values.last ?? 0 } ?? 120_000
            let series = [monitor?.down.values ?? sample, monitor?.up.values ?? sample.map { $0 * 0.5 }]
            return Reading(
                level: nil, value: "↓ " + ByteText.string(down) + "/s",
                caption: "↑ " + ByteText.string(up) + "/s", series: series,
                // Ruhiges Netz soll nicht wie Volllast aussehen.
                ceiling: monitor == nil ? 1 : max(series.joined().max() ?? 0, 100_000)
            )
        case .disk:
            let free = monitor?.diskFree ?? 312e9
            let total = monitor?.diskTotal ?? 994e9
            let used = total > 0 ? 1 - free / total : 0
            return Reading(
                level: used, value: ByteText.string(free),
                caption: String(localized: "system.free", bundle: .docky), series: [], ceiling: 1
            )
        case .temperature:
            if let monitor, let celsius = monitor.celsius {
                return Reading(
                    level: ChipTemperature.level(celsius), value: Temperature.text(celsius, fahrenheit: nil),
                    caption: "", series: [monitor.celsiusHistory.values], ceiling: 1
                )
            }
            // Ohne Sensoren der Wärmezustand, den macOS meldet.
            let state = monitor?.thermal ?? .nominal
            let key = "system.thermal.\(state.rawValue)"
            return Reading(
                level: Double(state.rawValue + 1) / 4,
                value: String(localized: String.LocalizationValue(key), bundle: .docky), caption: "",
                series: [monitor?.thermalHistory.values ?? sample], ceiling: 1
            )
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

    @ViewBuilder private func ring(_ reading: Reading) -> some View {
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

    private func graph(_ reading: Reading) -> some View {
        VStack(spacing: size * 0.04) {
            HStack(spacing: size * 0.07) {
                icon
                if options.metric == .network {
                    text(reading.value, 0.15)
                    Spacer(minLength: 0)
                    text(reading.caption, 0.15).opacity(0.8)
                } else {
                    text(Self.title(options.metric), 0.17).opacity(0.7)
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

/// Die drei größten Prozesse beim Darüberfahren.
struct ProcessDetails: View {
    let metric: SystemMetric
    let top: TopProcesses

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: SystemWidgetView.title(metric)).font(.headline)
            // Immer drei Zeilen, damit das Fenster seine Größe behält.
            ForEach(0..<3, id: \.self) { index in
                let process = top.processes.indices.contains(index) ? top.processes[index] : nil
                HStack {
                    Text(verbatim: process?.name ?? "…").lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 12)
                    Text(verbatim: process.map(value) ?? "").foregroundStyle(.secondary)
                }
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: 250)
        .task { await top.run(metric: metric) }
    }

    private func value(_ process: ProcessUsage) -> String {
        metric == .ram
            ? ByteText.string(process.memoryBytes)
            : "\(Int(process.cpu.rounded())) %"
    }
}
