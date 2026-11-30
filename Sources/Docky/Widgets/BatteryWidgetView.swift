import DockyCore
import SwiftUI

/// Beispielwerte für die Vorschau in der Galerie.
private enum BatterySample {
    static let devices: [BatteryDevice] = [
        BatteryDevice(
            id: BatteryDevice.macID, name: "Mac", kind: .mac, percent: 68, isCharging: false, onPower: false,
            time: .minutes(250)
        ),
        BatteryDevice(id: "mouse", name: "Magic Mouse", kind: .mouse, percent: 14),
        BatteryDevice(id: "keyboard", name: "Magic Keyboard", kind: .keyboard, percent: 87, isCharging: true),
        BatteryDevice(id: "headphones", name: "AirPods", kind: .headphones),
    ]

    /// Eine fallende Kurve mit einer Lücke.
    static func history(now: Date) -> BatteryHistory {
        var history = BatteryHistory()
        for step in 0..<12 where step != 5 && step != 6 {
            // Mitten in den Abschnitten, damit beim Zeichnen keiner verrutscht.
            let age = BatteryHistory.window * (Double(11 - step) + 0.5) / 12
            history.record(
                [BatteryDevice(id: BatteryDevice.macID, name: "Mac", kind: .mac, percent: 90 - step * 2)],
                at: now - age
            )
        }
        return history
    }
}

/// Die Texte und Zeichen zu einem Gerät, gemeinsam für Widget, Details und VoiceOver.
private enum BatteryText {
    static func symbol(_ kind: BatteryDeviceKind) -> String {
        switch kind {
        case .mac: "laptopcomputer"
        case .mouse: "computermouse.fill"
        case .keyboard: "keyboard.fill"
        case .trackpad: "rectangle.and.hand.point.up.left.fill"
        case .headphones: "headphones"
        case .other: "dot.radiowaves.left.and.right"
        }
    }

    /// Die Warnung auch als Form, nicht nur als Farbe.
    static func symbol(_ warning: BatteryWarning) -> String? {
        switch warning {
        case .none: nil
        case .low: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    static func percent(_ device: BatteryDevice) -> String {
        device.percent.map { "\($0) %" } ?? String(localized: "battery.noValue", bundle: .docky)
    }

    /// „lädt“, „am Netz“ und die Warnung, soweit bekannt.
    static func states(_ device: BatteryDevice, warning: BatteryWarning) -> [String] {
        var result: [String] = []
        if device.isCharging == true {
            result.append(String(localized: "battery.charging", bundle: .docky))
        } else if device.onPower == true {
            result.append(String(localized: "battery.onPower", bundle: .docky))
        }
        switch warning {
        case .none: break
        case .low: result.append(String(localized: "battery.low", bundle: .docky))
        case .critical: result.append(String(localized: "battery.critical", bundle: .docky))
        }
        return result
    }

    /// Die Restzeit als Satzteil; `nil` ohne Angabe.
    static func time(_ device: BatteryDevice) -> String? {
        switch device.time {
        case .unknown:
            return nil
        case .calculating:
            return String(localized: "battery.calculating", bundle: .docky)
        case let .minutes(minutes):
            let clock = BatteryTime.clock(minutes)
            return device.isCharging == true
                ? String(localized: "battery.timeToFull \(clock)", bundle: .docky)
                : String(localized: "battery.timeToEmpty \(clock)", bundle: .docky)
        }
    }

    static func spoken(_ device: BatteryDevice, warning: BatteryWarning) -> String {
        let parts = [percent(device)] + states(device, warning: warning) + [time(device)].compactMap { $0 }
        return "\(device.name): \(parts.joined(separator: ", "))"
    }
}

struct BatteryWidgetView: View {
    let options: BatteryOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: BatteryService?
    /// Die Warnschwellen der Notch-Hinweise.
    let settings: NoticeSettings

    /// Zellen neben dem Verlauf des Mac und ohne ihn.
    private static let cellsBesideHistory = 4
    private static let cellsAlone = 6
    private static let historyBars = 12

    var body: some View {
        if let service {
            if let devices = service.devices {
                content(options.visible(devices), history: service.history)
            } else {
                notice("arrow.clockwise", String(localized: "battery.loading", bundle: .docky))
            }
        } else {
            // Die Vorschau zeigt das Beispiel und misst nichts.
            content(BatteryDevices.sorted(BatterySample.devices), history: BatterySample.history(now: Date()))
        }
    }

    @ViewBuilder private func content(_ devices: [BatteryDevice], history: BatteryHistory) -> some View {
        if let critical = BatteryDevices.mostCritical(devices, settings: settings) {
            Group {
                switch options.style {
                case .small: small(critical)
                case .wide: wide(devices, history: history)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken(options.style == .small ? [critical] : devices)))
        } else {
            notice("bolt.slash", String(localized: "battery.empty", bundle: .docky))
        }
    }

    private func notice(_ symbol: String, _ message: String) -> some View {
        VStack(spacing: size * 0.06) {
            Image(systemName: symbol).font(.system(size: size * 0.28))
            InstrumentLabel(message, tile: size)
        }
        .padding(.horizontal, size * 0.08)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func spoken(_ devices: [BatteryDevice]) -> String {
        ([String(localized: "widget.battery", bundle: .docky)] + devices.map {
            BatteryText.spoken($0, warning: .of($0, settings: settings))
        }).joined(separator: ". ")
    }

    private func symbol(_ name: String, factor: CGFloat = 0.13, color: ColorRole = .ink) -> some View {
        Image(systemName: name)
            .font(.system(size: size * factor, weight: .semibold))
            .foregroundStyle(.instrument(color))
    }

    /// Laden und Warnung als Zeichen.
    private func marks(_ device: BatteryDevice, warning: BatteryWarning) -> some View {
        HStack(spacing: size * 0.02) {
            if device.isCharging == true { symbol("bolt.fill") }
            if let name = BatteryText.symbol(warning) { symbol(name, color: .signal) }
        }
    }

    /// Ohne Angabe: ein gestrichelter, leerer Rahmen statt eines Füllstands.
    private var dashed: some View {
        RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
            .strokeBorder(
                .instrument(.secondaryInk),
                style: StrokeStyle(lineWidth: max(size * 0.016, 0.75), dash: [size * 0.05, size * 0.035])
            )
    }

    /// Klein: das dringendste Gerät mit seinem Stand in Segmentzellen.
    private func small(_ device: BatteryDevice) -> some View {
        let warning = BatteryWarning.of(device, settings: settings)
        let isSignal = Signal.battery(warning)
        return VStack(alignment: .leading, spacing: size * 0.04) {
            HStack(spacing: size * 0.04) {
                symbol(BatteryText.symbol(device.kind))
                InstrumentLabel(device.name, tile: size)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let percent = device.percent {
                HStack(spacing: size * 0.02) {
                    InstrumentDigits("\(percent) %", tile: size, weight: .bold, color: isSignal ? .signal : .ink)
                    Spacer(minLength: 0)
                    marks(device, warning: warning)
                }
                .frame(maxHeight: .infinity)
                SegmentBar(level: Double(percent) / 100, count: 8, isSignal: isSignal)
                    .frame(height: size * 0.18)
            } else {
                InstrumentLabel(String(localized: "battery.noValue", bundle: .docky), tile: size, color: .ink)
                    .padding(.horizontal, size * 0.04)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(dashed)
            }
        }
        .padding(.horizontal, size * 0.1)
        .padding(.vertical, size * 0.1)
    }

    /// Breit: eine Zelle je Gerät, daneben Restzeit und Verlauf des Mac.
    private func wide(_ devices: [BatteryDevice], history: BatteryHistory) -> some View {
        let mac = devices.first { $0.kind == .mac }
        let cells = BatteryDevices.cells(
            devices, capacity: mac == nil ? Self.cellsAlone : Self.cellsBesideHistory
        )
        return HStack(spacing: size * 0.08) {
            HStack(spacing: 0) {
                ForEach(cells.shown) { cell($0) }
                if cells.more > 0 {
                    InstrumentDigits("+\(cells.more)", tile: size, role: .caption, weight: .bold)
                        .frame(width: size * 0.34)
                }
            }
            if let mac {
                Rectangle().fill(.instrument(.line)).frame(width: 1)
                macPanel(mac, history: history, showsPercent: !cells.shown.contains { $0.id == mac.id })
            }
        }
        .padding(.horizontal, size * 0.1)
        .padding(.vertical, size * 0.08)
    }

    private func cell(_ device: BatteryDevice) -> some View {
        let warning = BatteryWarning.of(device, settings: settings)
        let isSignal = Signal.battery(warning)
        return VStack(spacing: size * 0.02) {
            marks(device, warning: warning).frame(height: size * 0.13)
            Group {
                if let percent = device.percent {
                    SegmentBar(level: Double(percent) / 100, count: 5, axis: .vertical, isSignal: isSignal)
                } else {
                    dashed
                }
            }
            .frame(width: size * 0.2)
            .frame(maxHeight: .infinity)
            if let percent = device.percent {
                InstrumentDigits(
                    "\(percent)", tile: size, role: .label, weight: .bold, color: isSignal ? .signal : .ink
                )
            } else {
                InstrumentLabel(String(localized: "battery.noValue.short", bundle: .docky), tile: size)
            }
            symbol(BatteryText.symbol(device.kind), color: .secondaryInk).frame(height: size * 0.14)
        }
        .frame(width: size * 0.34)
    }

    /// - Parameter showsPercent: Der Mac steckt im „+n“, sein Stand steht deshalb hier.
    private func macPanel(_ mac: BatteryDevice, history: BatteryHistory, showsPercent: Bool) -> some View {
        let caption: String
        let value: String?
        switch mac.time {
        case let .minutes(minutes):
            value = BatteryTime.clock(minutes)
            caption = mac.isCharging == true
                ? String(localized: "battery.untilFull", bundle: .docky)
                : String(localized: "battery.untilEmpty", bundle: .docky)
        case .calculating:
            value = "–:––"
            caption = String(localized: "battery.calculating", bundle: .docky)
        case .unknown:
            value = nil
            caption = mac.onPower == true
                ? String(localized: "battery.onPower", bundle: .docky)
                : String(localized: "battery.noTime", bundle: .docky)
        }
        let series = history.series(for: mac.id, now: Date(), count: Self.historyBars)
        return VStack(alignment: .leading, spacing: size * 0.02) {
            InstrumentLabel(caption, tile: size)
            HStack(spacing: size * 0.05) {
                // Restzeit und Verlauf gehören dem Mac.
                symbol(BatteryText.symbol(mac.kind), color: .secondaryInk)
                if showsPercent, let percent = mac.percent {
                    InstrumentDigits("\(percent) %", tile: size, role: .caption, weight: .bold)
                }
                if let value {
                    InstrumentDigits(value, tile: size, role: .caption, weight: .bold)
                }
            }
            // Abschnitte ohne Messung bleiben als blasser Strich stehen.
            TickerBand(bars: series.map { value in value.map { max($0, 0.01) } ?? 0 })
                .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Alle Geräte beim Darüberfahren.
struct BatteryDetails: View {
    let options: BatteryOptions
    let model: AppModel

    private static let rows = 8

    var body: some View {
        let devices = options.visible(model.widgets.battery.devices ?? [])
        let settings = model.document.settings.notch.notices
        VStack(alignment: .leading, spacing: 10) {
            Text("widget.battery", bundle: .docky).font(.headline)
            ForEach(devices.prefix(Self.rows)) { device in
                row(device, warning: .of(device, settings: settings))
            }
            if devices.count > Self.rows {
                Text("battery.more \(devices.count - Self.rows)", bundle: .docky)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: 300)
    }

    private func row(_ device: BatteryDevice, warning: BatteryWarning) -> some View {
        let color: ColorRole = Signal.battery(warning) ? .signal : .ink
        var details = BatteryText.states(device, warning: warning)
        if let time = BatteryText.time(device) { details.append(time) }
        return HStack(spacing: 10) {
            Image(systemName: BatteryText.symbol(device.kind)).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: device.name).lineLimit(1).truncationMode(.middle)
                if !details.isEmpty {
                    Text(verbatim: details.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let name = BatteryText.symbol(warning) {
                Image(systemName: name).foregroundStyle(.instrument(.signal))
            }
            Text(verbatim: BatteryText.percent(device))
                .bold(device.percent != nil)
                .foregroundStyle(.instrument(device.percent == nil ? .secondaryInk : color))
                .fixedSize()
        }
    }
}
