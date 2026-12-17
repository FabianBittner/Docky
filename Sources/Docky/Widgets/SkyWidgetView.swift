import DockyCore
import SwiftUI

/// Sonnenbogen und Mondphase, ohne Netz berechnet.
struct SkyWidgetView: View {
    let options: SkyOptions
    let size: CGFloat
    let isPreview: Bool
    let isActive: Bool
    let design: WidgetDesign

    private static let sample = WeatherPlace(name: "Berlin", latitude: 52.52, longitude: 13.405)

    var body: some View {
        Group {
            if isPreview {
                content(now: previewTime)
            } else if isActive {
                TimelineView(.everyMinute) { content(now: $0.date) }
            } else {
                content(now: Date())
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var place: WeatherPlace? { options.place ?? (isPreview ? Self.sample : nil) }

    /// Vorschauen zeigen immer Tag, sonst wäre der Bogen abends leer.
    private var previewTime: Date {
        let place = place ?? Self.sample
        return SkyText.sun(place, .now).noon + 5400
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if options.style == .moon {
            moonTile(now)
        } else if let place {
            if options.style == .sun {
                sunTile(place, now).padding(size * 0.1)
            } else {
                HStack(spacing: size * 0.14) {
                    sunTile(place, now).frame(width: size * 1.45)
                    MoonDisc(phase: MoonPhase(at: now), isSouthern: place.latitude < 0, design: design)
                        .frame(width: size * 0.5, height: size * 0.5)
                    VStack(alignment: .leading, spacing: size * 0.02) {
                        let phase = MoonPhase(at: now)
                        label(SkyText.name(phase), 0.13).lineLimit(2)
                        digits("\(Int((phase.illumination * 100).rounded())) %", 0.17)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, size * 0.12)
                .padding(.vertical, size * 0.1)
            }
        } else {
            TileNotice(
                symbol: "mappin.and.ellipse", text: String(localized: "weather.choosePlace", bundle: .docky),
                size: size, isWide: options.style == .both, design: design
            )
        }
    }

    private func moonTile(_ now: Date) -> some View {
        let phase = MoonPhase(at: now)
        return VStack(spacing: size * 0.05) {
            MoonDisc(phase: phase, isSouthern: (options.place?.latitude ?? 1) < 0, design: design)
                .frame(width: size * 0.56, height: size * 0.56)
            digits("\(Int((phase.illumination * 100).rounded())) %", 0.16)
        }
    }

    private func sunTile(_ place: WeatherPlace, _ now: Date) -> some View {
        let sun = SkyText.sun(place, now)
        let next = SkyText.next(place, now)
        return VStack(spacing: size * 0.05) {
            SunArc(progress: sun.progress(now: now), design: design)
            HStack(spacing: size * 0.04) {
                if let symbol = next.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.13, weight: .semibold))
                        .foregroundStyle(design == .classic ? AnyShapeStyle(.orange) : AnyShapeStyle(.instrument(.secondaryInk)))
                }
                digits(next.text, 0.17)
            }
        }
    }

    @ViewBuilder private func digits(_ string: String, _ scale: CGFloat) -> some View {
        if design == .classic {
            label(string, scale, .bold).monospacedDigit()
        } else {
            InstrumentDigits(string, tile: size, role: .caption)
        }
    }

    private func label(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: design == .classic ? .rounded : .default))
            .minimumScaleFactor(0.6)
    }
}

/// Die Bahn der Sonne über dem Horizont; `progress` ist `nil` bei Nacht.
struct SunArc: View {
    let progress: Double?
    let design: WidgetDesign

    var body: some View {
        Canvas { context, size in
            let line = max(size.height * 0.07, 1)
            let dot = size.height * 0.15
            func point(_ x: Double) -> CGPoint {
                CGPoint(
                    x: dot + x * (size.width - 2 * dot),
                    y: size.height - line - sin(x * .pi) * (size.height - line - 2 * dot)
                )
            }
            func arc(to end: Double) -> Path {
                var path = Path()
                path.move(to: point(0))
                for step in 1...40 { path.addLine(to: point(end * Double(step) / 40)) }
                return path
            }
            let isClassic = design == .classic
            let dim = isClassic ? GraphicsContext.Shading.color(.gray.opacity(0.4)) : .style(.instrument(.dimmed))
            let bright = isClassic ? GraphicsContext.Shading.color(.orange) : .style(.instrument(.ink))
            let stroke = StrokeStyle(lineWidth: line, lineCap: .round)
            context.stroke(arc(to: 1), with: dim, style: stroke)
            guard let progress else { return }
            if progress > 0.01 { context.stroke(arc(to: progress), with: bright, style: stroke) }
            let center = point(progress)
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)),
                with: isClassic ? .color(.yellow) : bright
            )
        }
    }
}

/// Der Mond, wie er am Himmel steht: zunehmend rechts beleuchtet, auf der Südhalbkugel links.
struct MoonDisc: View {
    @Environment(\.colorScheme) private var scheme
    let phase: MoonPhase
    var isSouthern = false
    let design: WidgetDesign

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let disc = Path(ellipseIn: CGRect(
                x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2
            ))
            let isClassic = design == .classic
            // Auf hellem Grund ist Tinte dunkel: Dann wird damit die Schattenseite gefüllt.
            let drawsShadow = !isClassic && scheme == .light
            let phase = drawsShadow ? MoonPhase(fraction: phase.fraction + 0.5) : phase
            context.fill(disc, with: isClassic ? .color(Color(RGBA(hex: 0x4A4E5C))) : .style(.instrument(.dimmed)))
            let side: CGFloat = phase.isWaxing != isSouthern ? 1 : -1
            // Die Schattengrenze ist eine halbe Ellipse.
            let edge = (phase.isWaxing ? 1 : -1) * cos(phase.fraction * 2 * .pi) * (isSouthern ? -1 : 1)
            var lit = Path()
            let steps = 48
            for step in 0...steps {
                let y = -1 + 2 * CGFloat(step) / CGFloat(steps)
                let p = CGPoint(x: center.x + side * (1 - y * y).squareRoot() * radius, y: center.y + y * radius)
                step == 0 ? lit.move(to: p) : lit.addLine(to: p)
            }
            for step in (0...steps).reversed() {
                let y = -1 + 2 * CGFloat(step) / CGFloat(steps)
                lit.addLine(to: CGPoint(x: center.x + edge * (1 - y * y).squareRoot() * radius, y: center.y + y * radius))
            }
            lit.closeSubpath()
            context.fill(lit, with: isClassic ? .color(Color(RGBA(hex: 0xF4EFD9))) : .style(.instrument(.ink)))
        }
    }
}

enum SkyText {
    static func sun(_ place: WeatherPlace, _ date: Date) -> SunTimes {
        SunTimes(on: date, latitude: place.latitude, longitude: place.longitude, calendar: .current)
    }

    /// Was als Nächstes kommt: Aufgang oder Untergang mit Uhrzeit.
    static func next(_ place: WeatherPlace, _ now: Date) -> (symbol: String?, text: String) {
        let today = sun(place, now)
        switch today.day {
        case .polarDay: return (nil, String(localized: "sky.polarDay", bundle: .docky))
        case .polarNight: return (nil, String(localized: "sky.polarNight", bundle: .docky))
        case let .normal(sunrise, sunset):
            if now < sunrise { return ("sunrise.fill", time(sunrise)) }
            if now < sunset { return ("sunset.fill", time(sunset)) }
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now) ?? now
            guard case let .normal(next, _) = sun(place, tomorrow).day else { return ("sunset.fill", time(sunset)) }
            return ("sunrise.fill", time(next))
        }
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func name(_ phase: MoonPhase) -> String {
        // Als fertige Zeichenkette, ein Literal mit Platzhalter ergäbe den Schlüssel „moon.%@“.
        let key = "moon." + phase.name.rawValue
        return String(localized: String.LocalizationValue(key), bundle: .docky)
    }

    static func symbol(_ phase: MoonPhase) -> String {
        switch phase.name {
        case .new: "moonphase.new.moon"
        case .waxingCrescent: "moonphase.waxing.crescent"
        case .firstQuarter: "moonphase.first.quarter"
        case .waxingGibbous: "moonphase.waxing.gibbous"
        case .full: "moonphase.full.moon"
        case .waningGibbous: "moonphase.waning.gibbous"
        case .lastQuarter: "moonphase.last.quarter"
        case .waningCrescent: "moonphase.waning.crescent"
        }
    }
}

struct SkyEditor: View {
    let options: Binding<SkyOptions>
    let service: WeatherService
    let search: PlaceSearch

    var body: some View {
        Picker(selection: options.style) {
            ForEach(SkyStyle.allCases, id: \.self) { Text(verbatim: WidgetTemplate.title($0)).tag($0) }
        } label: {
            Text("widget.style", bundle: .docky)
        }
        WeatherPlacePicker(
            place: options.place, service: service, search: search, loadsWeather: false, privacy: "sky.privacy"
        )
    }
}
