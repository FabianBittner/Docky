import DockyCore
import SwiftUI

extension TransitBoard {
    /// Beispielwerte für die Vorschau in der Galerie.
    static func sample(now: Date) -> TransitBoard {
        func departure(
            _ line: String, _ product: TransitProduct, _ direction: String, minutes: Int,
            delay: Int = 0, cancelled: Bool = false
        ) -> TransitDeparture {
            // Etwas Luft, damit beim Zeichnen nicht schon eine Minute fehlt.
            let time = now + Double(minutes * 60 + 30)
            return TransitDeparture(
                tripId: line, line: line, product: product, direction: direction,
                planned: time - Double(delay * 60), expected: cancelled ? nil : time,
                delaySeconds: cancelled ? nil : delay * 60, isCancelled: cancelled
            )
        }
        return TransitBoard(fetched: now, departures: [
            departure("U5", .subway, "Hönow", minutes: 3),
            departure("M4", .tram, "Falkenberg", minutes: 7, delay: 2),
            departure("S7", .suburban, "Potsdam Hbf", minutes: 11, cancelled: true),
        ])
    }
}

/// Die Linie auf einer Plakette in der Farbe ihres Verkehrsmittels.
private struct LinePlate: View {
    let departure: TransitDeparture
    let width: CGFloat
    let height: CGFloat
    let fontSize: CGFloat

    var body: some View {
        Text(verbatim: departure.line)
            .font(InstrumentFont.digits(size: fontSize, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, height * 0.12)
            .frame(width: width, height: height)
            .background(
                Color(Self.color(departure.product)),
                in: RoundedRectangle(cornerRadius: height * 0.22, style: .continuous)
            )
    }

    /// Gedeckt und ohne Bernstein, das der Signalfarbe vorbehalten ist.
    static func color(_ product: TransitProduct) -> RGBA {
        switch product {
        case .suburban: RGBA(hex: 0x2F6B4A)
        case .subway: RGBA(hex: 0x2C5282)
        case .tram: RGBA(hex: 0x8C3636)
        case .bus: RGBA(hex: 0x6B4380)
        case .ferry: RGBA(hex: 0x23686F)
        case .express: RGBA(hex: 0x4A505A)
        case .regional: RGBA(hex: 0x7C3A55)
        case .unknown: RGBA(hex: 0x55585C)
        }
    }
}

struct TransitWidgetView: View {
    let options: TransitOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: TransitService?
    let isActive: Bool

    var body: some View {
        // Zwischen den Abrufen zählen die Minuten weiter, aber nur bei sichtbarem Widget.
        if isActive, service != nil {
            TimelineView(.periodic(from: .now, by: 15)) { _ in state(now: Date()) }
        } else {
            state(now: Date())
        }
    }

    @ViewBuilder private func state(now: Date) -> some View {
        if let service {
            if let stop = options.stop {
                let failed = service.failed.contains(stop.cacheKey)
                if let board = service.board(for: stop) {
                    content(
                        board, board.visible(options: options, now: now), name: stop.name,
                        isOutdated: Signal.transit(board, failed: failed, now: now), now: now
                    )
                } else if failed {
                    notice("wifi.slash", String(localized: "transit.unavailable", bundle: .docky))
                } else {
                    notice("arrow.clockwise", String(localized: "transit.loading", bundle: .docky))
                }
            } else {
                notice("mappin.and.ellipse", String(localized: "transit.chooseStop", bundle: .docky))
            }
        } else {
            // Die Vorschau zeigt das Beispiel ungefiltert und fragt nichts ab.
            let sample = TransitBoard.sample(now: now)
            content(sample, sample.departures, name: options.stop?.name ?? "Alexanderplatz", isOutdated: false, now: now)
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

    private func content(
        _ board: TransitBoard, _ visible: [TransitDeparture], name: String, isOutdated: Bool, now: Date
    ) -> some View {
        let shown = Array(visible.prefix(options.style.rows))
        return VStack(spacing: size * 0.02) {
            if shown.isEmpty {
                InstrumentLabel(name, tile: size)
                InstrumentLabel(String(localized: "transit.none", bundle: .docky), tile: size, color: .ink)
            } else {
                switch options.style {
                case .small:
                    next(shown[0], compact: isOutdated, now: now)
                case .wide:
                    ForEach(shown) { row($0, compact: isOutdated, now: now) }
                }
            }
            if isOutdated {
                HStack(spacing: size * 0.04) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.system(size: size * 0.12))
                        .foregroundStyle(.instrument(.signal))
                    InstrumentLabel(Self.updated(board), tile: size, color: .signal)
                }
            }
        }
        .padding(.horizontal, size * 0.14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken(shown, name: name, board: isOutdated ? board : nil, now: now)))
    }

    /// Klein: Linie und Richtung, darunter groß die Minuten.
    private func next(_ departure: TransitDeparture, compact: Bool, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: size * 0.07) {
                plate(departure, height: size * 0.21)
                direction(departure)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: size * 0.05) {
                if departure.isCancelled {
                    InstrumentDigits(
                        String(localized: "transit.cancelled", bundle: .docky), tile: size, role: .value,
                        weight: .bold, color: color(departure)
                    )
                } else {
                    InstrumentDigits(
                        "\(departure.minutesUntil(now: now))", tile: size,
                        role: compact ? .value : .display, weight: .bold
                    )
                    InstrumentLabel(String(localized: "transit.min", bundle: .docky), tile: size)
                    Spacer(minLength: 0)
                    delay(departure, role: .caption)
                }
            }
            .frame(maxWidth: .infinity, minHeight: size * (compact ? 0.4 : 0.52), alignment: .leading)
        }
        .opacity(opacity(departure, now: now))
    }

    /// Breit: eine Zeile der Anzeigetafel.
    private func row(_ departure: TransitDeparture, compact: Bool, now: Date) -> some View {
        HStack(spacing: size * 0.08) {
            plate(departure, height: size * (compact ? 0.21 : 0.24))
            direction(departure)
            Spacer(minLength: 0)
            if departure.isCancelled {
                InstrumentLabel(
                    String(localized: "transit.cancelled", bundle: .docky), tile: size, color: color(departure)
                )
            } else {
                delay(departure, role: .label)
                HStack(alignment: .firstTextBaseline, spacing: size * 0.02) {
                    InstrumentDigits("\(departure.minutesUntil(now: now))", tile: size, role: .caption, weight: .bold)
                    InstrumentLabel(String(localized: "transit.min", bundle: .docky), tile: size)
                }
                .frame(width: size * 0.6, alignment: .trailing)
            }
        }
        .frame(height: size * (compact ? 0.23 : 0.27))
        .opacity(opacity(departure, now: now))
    }

    private func plate(_ departure: TransitDeparture, height: CGFloat) -> some View {
        LinePlate(departure: departure, width: size * 0.5, height: height, fontSize: size * 0.15)
    }

    private func direction(_ departure: TransitDeparture) -> some View {
        Text(verbatim: departure.direction)
            .font(InstrumentFont.text(.label, tile: size))
            .foregroundStyle(.instrument(.ink))
            .strikethrough(departure.isCancelled)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder private func delay(_ departure: TransitDeparture, role: TypeRole) -> some View {
        if let minutes = departure.delayMinutes {
            InstrumentDigits("+\(minutes)", tile: size, role: role, weight: .bold, color: color(departure))
        }
    }

    private func color(_ departure: TransitDeparture) -> ColorRole {
        Signal.transit(departure) ? .signal : .ink
    }

    /// Nicht mehr zu schaffende Fahrten treten zurück; ein Ausfall bleibt deutlich.
    private func opacity(_ departure: TransitDeparture, now: Date) -> Double {
        departure.isCancelled || departure.isReachable(walkMinutes: options.walkMinutes, now: now) ? 1 : 0.4
    }

    static func updated(_ board: TransitBoard) -> String {
        let time = board.fetched.formatted(date: .omitted, time: .shortened)
        return String(localized: "transit.updated \(time)", bundle: .docky)
    }

    private func spoken(
        _ departures: [TransitDeparture], name: String, board: TransitBoard?, now: Date
    ) -> String {
        var parts = [name]
        if departures.isEmpty { parts.append(String(localized: "transit.none", bundle: .docky)) }
        for departure in departures {
            var text = "\(departure.line) \(departure.direction), "
            if departure.isCancelled {
                text += String(localized: "transit.cancelled", bundle: .docky)
            } else {
                text += "\(departure.minutesUntil(now: now)) "
                    + String(localized: "transit.min", bundle: .docky)
                if let delay = departure.delayMinutes { text += " +\(delay)" }
                if !departure.isReachable(walkMinutes: options.walkMinutes, now: now) {
                    text += ", " + String(localized: "transit.unreachable", bundle: .docky)
                }
            }
            parts.append(text)
        }
        if let board { parts.append(Self.updated(board)) }
        return parts.joined(separator: ", ")
    }
}

/// Mehr Abfahrten beim Darüberfahren.
struct TransitDetails: View {
    let options: TransitOptions
    let service: TransitService

    var body: some View {
        if let stop = options.stop, let board = service.board(for: stop) {
            let now = Date()
            let departures = Array(board.visible(options: options, now: now).prefix(10))
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: stop.name).font(.headline)
                    if !stop.place.isEmpty {
                        Text(verbatim: stop.place).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if service.failed.contains(stop.cacheKey) {
                    Label {
                        Text("transit.unavailable", bundle: .docky)
                    } icon: {
                        Image(systemName: "wifi.slash")
                    }
                    .font(.caption)
                }
                if departures.isEmpty {
                    Text("transit.none", bundle: .docky).foregroundStyle(.secondary)
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                        ForEach(departures) { row($0, now: now) }
                    }
                }
                Text(verbatim: TransitWidgetView.updated(board)).font(.caption2).foregroundStyle(.secondary)
                Text("transit.source", bundle: .docky).font(.caption2).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .padding(16)
            .fixedSize()
        }
    }

    private func row(_ departure: TransitDeparture, now: Date) -> some View {
        let color: ColorRole = Signal.transit(departure) ? .signal : .ink
        return GridRow {
            LinePlate(departure: departure, width: 48, height: 18, fontSize: 12)
            Text(verbatim: departure.direction)
                .strikethrough(departure.isCancelled)
                .lineLimit(1)
                .frame(width: 220, alignment: .leading)
            Group {
                if departure.isCancelled {
                    Text("transit.cancelled", bundle: .docky).foregroundStyle(.instrument(color))
                } else {
                    HStack(spacing: 4) {
                        Text(verbatim: "\(departure.minutesUntil(now: now))").bold()
                        Text("transit.min", bundle: .docky)
                        if let delay = departure.delayMinutes {
                            Text(verbatim: "+\(delay)").bold().foregroundStyle(.instrument(color))
                        }
                    }
                }
            }
            .fixedSize()
            .gridColumnAlignment(.trailing)
            if let platform = departure.platform {
                // Haltepunkte von Bus und Tram heißen schon „Pos. 6“ und sind keine Gleise.
                Group {
                    if platform.hasPrefix("Pos") {
                        Text(verbatim: platform)
                    } else {
                        Text("transit.platform \(platform)", bundle: .docky)
                    }
                }
                .foregroundStyle(.secondary)
            } else {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
            }
        }
        .opacity(
            departure.isCancelled || departure.isReachable(walkMinutes: options.walkMinutes, now: now) ? 1 : 0.4
        )
    }
}
