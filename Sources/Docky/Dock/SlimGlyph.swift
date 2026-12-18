import AppKit
import DockyCore
import SwiftUI

/// Ein Widget in der Größe eines kleinen Symbols: nur der eine Wert, auf den es ankommt. Alles
/// Weitere zeigt die Karte.
struct SlimGlyph: View {
    @Environment(\.colorScheme) private var scheme
    let widget: DockWidget
    let size: CGFloat
    /// `nil` in der Vorschau, dann mit Beispielwerten.
    let hub: WidgetHub?
    let design: WidgetDesign
    let isActive: Bool

    /// Was gezeichnet wird.
    private enum Reading {
        case symbol(String, Color?)
        /// Symbol über einem kurzen Wert.
        case value(symbol: String, text: String, tint: Color?)
        /// Füllstand als Ring um einen Wert.
        case ring(level: Double, text: String, tint: Color, symbol: String? = nil)
        /// Zwei Zeilen, die obere kräftig.
        case stack(String, String, tint: Color?)
        case image(NSImage)
    }

    var body: some View {
        if isActive {
            // Uhr, Countdown und Abfahrten gehen auch ohne neue Daten weiter.
            TimelineView(.periodic(from: .now, by: interval)) { draw(reading(now: $0.date)) }
        } else {
            draw(reading(now: Date()))
        }
    }

    private var interval: TimeInterval {
        switch widget.kind {
        case .clock, .transit: 5
        default: 60
        }
    }

    // MARK: - Zeichnen

    @ViewBuilder private func draw(_ reading: Reading) -> some View {
        Group {
            switch reading {
            case let .symbol(name, tint):
                icon(name, size * 0.72, tint)
            case let .value(symbol, value, tint):
                VStack(spacing: size * 0.02) {
                    icon(symbol, size * 0.48, tint)
                    text(value, size * 0.42)
                }
            case let .ring(level, value, tint, symbol):
                let line = max(size * 0.07, 1.5)
                ZStack {
                    // Kein `.primary`: Auf Glas würde daraus helles Weiß.
                    Circle().stroke(Color.gray.opacity(0.35), lineWidth: line)
                    Circle()
                        .trim(from: 0, to: min(max(level, 0.01), 1))
                        .stroke(tone(tint), style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if let symbol, size >= 22 {
                        VStack(spacing: 0) {
                            icon(symbol, size * 0.3, nil).fontWeight(.ultraLight)
                            text(value, size * 0.24, .regular)
                        }
                    } else {
                        text(value, size * 0.4, .regular).padding(line * 1.4)
                    }
                }
                .padding(line / 2)
                .animation(.easeOut(duration: 0.8), value: level)
            case let .stack(top, bottom, tint):
                VStack(spacing: -size * 0.1) {
                    text(top, size * 0.54, .bold).foregroundStyle(tint.map(tone) ?? AnyShapeStyle(.primary))
                    text(bottom, size * 0.54, .medium).opacity(0.8)
                }
            case let .image(image):
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            }
        }
        .frame(width: size, height: size)
    }

    /// „Instrument“ kennt nur Tinte und die eine Signalfarbe.
    private func tone(_ color: Color) -> AnyShapeStyle {
        design == .classic ? AnyShapeStyle(color) : AnyShapeStyle(.instrument(.ink))
    }

    private func icon(_ name: String, _ side: CGFloat, _ tint: Color?) -> some View {
        Image(systemName: name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            // Manche Symbole bringen eigene, helle Farben mit; im hellen Modus wären sie unsichtbar.
            .symbolRenderingMode(.monochrome)
            .frame(width: side, height: side)
            .foregroundStyle(tint.map(tone) ?? AnyShapeStyle(.primary))
    }

    private func text(_ string: String, _ height: CGFloat, _ weight: Font.Weight = .bold) -> some View {
        Text(verbatim: string)
            .font(.system(size: height, weight: weight, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    // MARK: - Werte

    private var fallback: Reading { .symbol(WidgetTemplate.symbol(widget.kind), nil) }

    private func reading(now: Date) -> Reading {
        switch widget {
        case let .clock(options):
            let face = ClockFace(date: now, options: options)
            return .stack(face.hour, face.minute, tint: nil)
        case let .weather(options):
            let report = hub == nil ? WeatherReport.sample : options.place.flatMap { hub?.weather.report(for: $0) }
            guard let report else { return fallback }
            return .value(
                symbol: report.condition.symbol(isDay: report.isDay),
                text: Temperature.text(report.temperature, fahrenheit: options.usesFahrenheit),
                tint: report.isDay ? .yellow : .indigo
            )
        case let .system(options):
            return system(options)
        case .music:
            guard let hub else { return .symbol("music.note", .pink) }
            if let artwork = hub.music.artwork { return .image(artwork) }
            return .symbol(hub.music.current?.isPlaying == true ? "waveform" : "music.note", .pink)
        case .calendar:
            return .stack(
                now.formatted(.dateTime.weekday(.narrow)), now.formatted(.dateTime.day(.defaultDigits)), tint: .red
            )
        case .pomodoro:
            let session = hub?.pomodoro.session ?? PomodoroSession()
            let minutes = Int(((hub?.pomodoro.remaining ?? 1500) / 60).rounded(.up))
            return .ring(
                level: 1 - (hub?.pomodoro.progress ?? 0.3), text: "\(minutes)",
                tint: session.phase == .focus ? .orange : .green, symbol: "timer"
            )
        case let .transit(options):
            let board = hub == nil ? TransitBoard.sample(now: now) : options.stop.flatMap { hub?.transit.board(for: $0) }
            guard let next = board?.visible(options: options, now: now).first(where: { !$0.isCancelled })
            else { return fallback }
            return .value(symbol: next.product.symbol, text: "\(next.minutesUntil(now: now))′", tint: .green)
        case let .dispatch(options):
            let entries: [DispatchEntry]
            if let hub {
                guard case let .board(shown, _, _) = hub.dispatch.display(options, now: now) else { return fallback }
                entries = shown
            } else {
                entries = DispatchEntry.samples
            }
            let failed = entries.contains { $0.state == .ciFailed }
            return .value(
                symbol: failed ? "exclamationmark.triangle.fill" : "checklist", text: "\(entries.count)",
                tint: failed ? .orange : nil
            )
        case let .battery(options):
            let devices = options.visible(hub?.battery.devices ?? [])
            guard hub != nil else { return .ring(level: 0.68, text: "68", tint: .green, symbol: "battery.75percent") }
            guard let device = BatteryDevices.sorted(devices).first, let percent = device.percent else { return fallback }
            return .ring(
                level: Double(percent) / 100, text: "\(percent)",
                tint: percent <= 10 ? .red : percent <= 20 ? .orange : .green, symbol: "battery.75percent"
            )
        case let .ticker(options):
            let quote: TickerQuote?
            if let hub {
                quote = options.assets.first.flatMap { hub.ticker.quote(for: $0, currency: options.currency) }
            } else {
                quote = .sample("XBT", currency: options.currency, now: now)
            }
            guard let change = quote?.changeFraction else { return fallback }
            return .value(
                symbol: change < 0 ? "arrow.down.right" : "arrow.up.right",
                text: String(format: "%.1f", locale: .current, abs(change) * 100),
                tint: change < 0 ? .red : .green
            )
        case let .dayCount(options):
            let count = DayCount(options, now: now, calendar: .current)
            guard let days = count?.days ?? (hub == nil ? 24 : nil) else { return fallback }
            return .value(symbol: "calendar.badge.clock", text: "\(abs(days))", tint: .orange)
        case let .note(options):
            // Die Zettelfarben sind Pastell und auf hellem Grund kaum zu sehen.
            return .symbol("note.text", scheme == .dark ? Color(options.color.rgba) : nil)
        case let .sky(options):
            guard options.style != .moon, let place = options.place else {
                return .symbol(SkyText.symbol(MoonPhase(at: now)), scheme == .dark ? .yellow : nil)
            }
            let next = SkyText.next(place, now)
            guard let symbol = next.symbol else { return .symbol("sun.horizon.fill", .orange) }
            return .value(symbol: symbol, text: next.text, tint: .orange)
        case let .shortcut(options):
            let phase = options.name.flatMap { hub?.shortcuts.phases[$0] }
            return .symbol(ShortcutWidgetView.symbol(phase) ?? options.symbol, phase == .failed ? .red : Color(options.color))
        case .gif, .toolbar:
            return fallback
        }
    }

    private func system(_ options: SystemOptions) -> Reading {
        let reading = SystemWidgetView(options: options, size: size, monitor: hub?.system).reading
        switch options.metric {
        case .network:
            return .symbol("arrow.up.arrow.down", .blue)
        case .temperature:
            guard hub?.system.celsius != nil || hub == nil else { return fallback }
            return .value(symbol: "thermometer.medium", text: hub == nil ? "52°" : reading.value, tint: .green)
        case .cpu, .ram, .disk:
            let level = reading.level ?? 0
            let color: Color = options.metric == .cpu ? .cyan : options.metric == .ram ? .orange : .yellow
            let symbol = options.metric == .cpu ? "cpu" : options.metric == .ram ? "memorychip" : "internaldrive"
            return .ring(
                level: level, text: "\(Int((level * 100).rounded()))",
                tint: Signal.load(level) ? .red : color, symbol: symbol
            )
        }
    }
}
