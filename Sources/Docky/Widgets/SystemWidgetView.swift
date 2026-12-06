import DockyCore
import SwiftUI

struct SystemWidgetView: View {
    let options: SystemOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let monitor: SystemMonitor?

    /// Was angezeigt wird; auch das klassische Design liest hier.
    struct Reading {
        /// Füllstand für Segmente und Zellen, `nil` beim Netz.
        var level: Double?
        var value: String
        var caption: String
        var series: [[Double]]
        /// Obergrenze der Grafik.
        var ceiling: Double
        var isSignal = false
        var segments = 10
    }

    var body: some View {
        let reading = reading
        Group {
            switch options.style {
            case .value: value(reading)
            case .graph: graph(reading)
            }
        }
        .padding(.horizontal, (options.style == .value ? Spacing.small : Spacing.inset).points(tile: size))
        .padding(.vertical, size * 0.11)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(Self.title(options.metric)): \(reading.value) \(reading.caption)"))
    }

    nonisolated static func title(_ metric: SystemMetric) -> String {
        let key = "system." + metric.rawValue
        return String(localized: String.LocalizationValue(key), bundle: .docky)
    }

    var reading: Reading {
        let sample = (0..<40).map { 0.35 + 0.2 * sin(Double($0) / 3) + 0.08 * sin(Double($0)) }
        func percent(_ history: SampleHistory?, preview: Double) -> Reading {
            let level = history.map { $0.values.last ?? 0 } ?? preview
            return Reading(
                level: level, value: "\(Int((level * 100).rounded())) %", caption: "",
                series: [history?.values ?? sample], ceiling: 1, isSignal: Signal.load(level)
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
                caption: String(localized: "system.free", bundle: .docky), series: [], ceiling: 1,
                isSignal: Signal.load(used)
            )
        case .temperature:
            let state = monitor?.thermal ?? .nominal
            if let monitor, let celsius = monitor.celsius {
                return Reading(
                    level: ChipTemperature.level(celsius), value: Temperature.text(celsius, fahrenheit: nil),
                    caption: "", series: [monitor.celsiusHistory.values], ceiling: 1,
                    isSignal: Signal.thermal(state.rawValue)
                )
            }
            // Ohne Sensoren der Wärmezustand, den macOS meldet.
            let key = "system.thermal.\(state.rawValue)"
            return Reading(
                level: Double(state.rawValue + 1) / 4,
                value: String(localized: String.LocalizationValue(key), bundle: .docky), caption: "",
                series: [monitor?.thermalHistory.values ?? sample], ceiling: 1,
                isSignal: Signal.thermal(state.rawValue), segments: 4
            )
        }
    }

    private func band(_ values: [Double], _ reading: Reading, count: Int, color: ColorRole) -> TickerBand {
        TickerBand(
            bars: DockyCore.TickerBand.bars(values: values, count: count, ceiling: reading.ceiling),
            color: color
        )
    }

    /// Zellen für den belegten Platz.
    private func cells(_ reading: Reading, count: Int, columns: Int) -> CellGrid {
        let lit = Segments.lit(level: reading.level ?? 0, count: count)
        return CellGrid(
            cells: (0..<count).map {
                CellGrid.Cell(state: $0 < lit ? (reading.isSignal ? .signal : .on) : .off)
            },
            layout: CellLayout(count: count, columns: columns)
        )
    }

    private func value(_ reading: Reading) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight.points(tile: size)) {
            if options.metric == .network {
                VStack(alignment: .leading, spacing: 0) {
                    InstrumentLabel(Self.title(options.metric), tile: size)
                    // Zahl samt Einheit braucht mehr Breite als ein Prozentwert.
                    InstrumentDigits(reading.value, tile: size * 0.74)
                    InstrumentDigits(reading.caption, tile: size, role: .label, color: .secondaryInk)
                }
                .fixedSize(horizontal: false, vertical: true)
                band(reading.series[0], reading, count: 14, color: .ink)
            } else {
                ValueReadout(
                    value: reading.value, label: Self.title(options.metric), tile: size,
                    isSignal: reading.isSignal
                )
                Spacer(minLength: 0)
                if options.metric == .disk {
                    cells(reading, count: 16, columns: 8).frame(height: size * 0.2)
                } else {
                    SegmentBar(level: reading.level ?? 0, count: reading.segments, isSignal: reading.isSignal)
                        .frame(height: size * 0.17)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func graph(_ reading: Reading) -> some View {
        let color: ColorRole = reading.isSignal ? .signal : .ink
        return VStack(spacing: Spacing.tight.points(tile: size)) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.small.points(tile: size)) {
                if options.metric == .network {
                    InstrumentDigits(reading.value, tile: size, role: .caption, weight: .bold)
                    Spacer(minLength: 0)
                    InstrumentDigits(reading.caption, tile: size, role: .caption, color: .secondaryInk)
                } else {
                    InstrumentLabel(
                        [Self.title(options.metric), reading.caption.nilIfEmpty].compactMap { $0 }
                            .joined(separator: " · "),
                        tile: size
                    )
                    Spacer(minLength: 0)
                    InstrumentDigits(reading.value, tile: size, color: color)
                }
            }
            if options.metric == .disk {
                cells(reading, count: 36, columns: 12).frame(maxHeight: .infinity)
            } else if options.metric == .network {
                // Oben Empfang, darunter blasser der Versand.
                GeometryReader { proxy in
                    VStack(spacing: size * 0.04) {
                        band(reading.series[0], reading, count: 30, color: .ink)
                            .frame(height: max((proxy.size.height - size * 0.04) * 0.62, 0))
                        band(reading.series[1], reading, count: 30, color: .secondaryInk)
                    }
                }
            } else {
                band(reading.series.first ?? [], reading, count: 30, color: color)
            }
        }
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
