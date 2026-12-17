import DockyCore
import SwiftUI

/// Tage bis zu einem Tag oder seit ihm.
struct DayCountWidgetView: View {
    let options: DayCountOptions
    let size: CGFloat
    let isPreview: Bool
    let isActive: Bool
    let design: WidgetDesign

    var body: some View {
        Group {
            if isActive {
                TimelineView(.everyMinute) { content(now: $0.date) }
            } else {
                content(now: Date())
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let count = DayCount(shown(now), now: now, calendar: .current) {
            switch options.style {
            case .small: small(count)
            case .wide: wide(count)
            }
        } else {
            TileNotice(symbol: "calendar.badge.plus", text: text("daycount.choose"), size: size, isWide: options.style == .wide, design: design)
        }
    }

    /// In der Galerie mit einem Beispiel.
    private func shown(_ now: Date) -> DayCountOptions {
        guard isPreview, options.day == nil else { return options }
        var sample = options
        sample.day = CalendarDay(now + 24 * 86400, calendar: .current)
        if sample.title.isEmpty { sample.title = text("daycount.sample") }
        return sample
    }

    private func small(_ count: DayCount) -> some View {
        VStack(spacing: 0) {
            number(count, scale: 0.42)
            if count.days != 0 { label(Self.unit(count.days), accent: true) }
            let title = shown(.now).title
            if !title.isEmpty { label(title, accent: false) }
        }
        .padding(.horizontal, size * 0.08)
    }

    private func wide(_ count: DayCount) -> some View {
        HStack(spacing: size * 0.18) {
            VStack(spacing: 0) {
                number(count, scale: 0.5)
                if count.days != 0 { label(Self.unit(count.days), accent: true) }
            }
            .frame(width: size * 1.05)
            VStack(alignment: .leading, spacing: size * 0.03) {
                let title = shown(.now).title
                line(title.isEmpty ? text("widget.dayCount") : title, 0.21, .bold).lineLimit(2)
                line(count.target.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()), 0.15, .medium)
                    .opacity(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, size * 0.12)
    }

    @ViewBuilder private func number(_ count: DayCount, scale: CGFloat) -> some View {
        let value = count.days == 0 ? text("calendar.today") : "\(abs(count.days))"
        if design == .classic {
            line(value, count.days == 0 ? scale * 0.6 : scale, .bold).monospacedDigit()
        } else {
            InstrumentDigits(value, tile: size, role: count.days == 0 ? .value : .display, weight: .bold)
        }
    }

    @ViewBuilder private func label(_ string: String, accent: Bool) -> some View {
        if design == .classic {
            line(string, 0.145, accent ? .bold : .medium)
                .foregroundStyle(accent ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                .opacity(accent ? 1 : 0.7)
        } else {
            InstrumentLabel(string, tile: size)
        }
    }

    private func line(_ string: String, _ scale: CGFloat, _ weight: Font.Weight) -> some View {
        Text(verbatim: string)
            .font(.system(size: size * scale, weight: weight, design: design == .classic ? .rounded : .default))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    static func unit(_ days: Int) -> String {
        switch days {
        case 1: String(localized: "daycount.day", bundle: .docky)
        case -1: String(localized: "daycount.dayAgo", bundle: .docky)
        case ..<0: String(localized: "daycount.daysAgo", bundle: .docky)
        default: String(localized: "daycount.days", bundle: .docky)
        }
    }

    private func text(_ key: String.LocalizationValue) -> String { String(localized: key, bundle: .docky) }
}

/// Hinweis in einer Kachel, der noch etwas fehlt.
struct TileNotice: View {
    let symbol: String
    let text: String
    let size: CGFloat
    let isWide: Bool
    let design: WidgetDesign

    var body: some View {
        VStack(spacing: size * 0.05) {
            Image(systemName: symbol).font(.system(size: size * 0.3))
            if design == .classic {
                Text(verbatim: text)
                    .font(.system(size: size * 0.14, weight: .semibold, design: .rounded))
                    .lineLimit(isWide ? 1 : 2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
            } else {
                InstrumentLabel(text, tile: size)
            }
        }
        .padding(.horizontal, size * 0.08)
    }
}

struct DayCountEditor: View {
    let options: Binding<DayCountOptions>

    var body: some View {
        TileStylePicker(style: options.style)
        Section {
            TextField(text: options.title) { Text("daycount.title", bundle: .docky) }
            DatePicker(selection: date, displayedComponents: .date) { Text("daycount.date", bundle: .docky) }
            Toggle(isOn: options.repeatsYearly) { Text("daycount.yearly", bundle: .docky) }
        }
        // Der gezeigte Tag soll auch ohne Änderung gelten.
        .onAppear {
            if options.wrappedValue.day == nil { options.wrappedValue.day = CalendarDay(Date(), calendar: .current) }
        }
    }

    private var date: Binding<Date> {
        Binding(
            get: { options.wrappedValue.day?.date(calendar: .current) ?? Date() },
            set: { options.wrappedValue.day = CalendarDay($0, calendar: .current) }
        )
    }
}

struct TileStylePicker: View {
    let style: Binding<TileStyle>

    var body: some View {
        Picker(selection: style) {
            ForEach(TileStyle.allCases, id: \.self) { Text(verbatim: WidgetTemplate.title($0)).tag($0) }
        } label: {
            Text("widget.style", bundle: .docky)
        }
    }
}
