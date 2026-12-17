import DockyCore
import SwiftUI

// Was beim Darüberfahren erscheint, für Widgets ohne eigene Datei dafür.

/// Überschrift und Zeilen mit Beschriftung und Wert.
struct DetailRows: View {
    let title: String
    var subtitle: String?
    let rows: [(label: LocalizedStringKey, value: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.headline).lineLimit(2)
                if let subtitle { Text(verbatim: subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        Text(row.label, bundle: .docky).foregroundStyle(.secondary)
                        Text(verbatim: row.value)
                    }
                }
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(minWidth: 200, alignment: .leading)
    }
}

struct ClockDetails: View {
    let options: ClockOptions

    var body: some View {
        // Der Takt beginnt auf der vollen Sekunde, sonst hinkte die Anzeige hinterher.
        TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
            let now = context.date
            let zone = options.timeZone.flatMap(TimeZone.init(identifier:)) ?? .current
            let calendar = Self.calendar(zone)
            let year = CalendarLogic.progress(.year, date: now, calendar: calendar)
            DetailRows(
                title: now.formatted(Self.style(zone).weekday(.wide).day().month(.wide).year()),
                subtitle: zone.localizedName(for: .shortGeneric, locale: .current),
                rows: [
                    ("details.time", now.formatted(Self.style(zone).hour().minute().second())),
                    ("details.week", "\(calendar.component(.weekOfYear, from: now))"),
                    ("details.dayOfYear", "\(year.done) / \(year.total)"),
                ]
            )
        }
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar.current
        calendar.timeZone = zone
        return calendar
    }

    private static func style(_ zone: TimeZone) -> Date.FormatStyle {
        var style = Date.FormatStyle.dateTime
        style.timeZone = zone
        return style
    }
}

/// Die nächsten Termine mit Tag und Uhrzeit.
struct CalendarDetails: View {
    let options: CalendarOptions
    let service: CalendarService

    var body: some View {
        let now = Date()
        let events = CalendarLogic.upcoming(
            service.events, now: now, hidden: options.hiddenCalendars, calendar: .current
        ).prefix(6)
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.headline)
            if events.isEmpty { Text("calendar.none", bundle: .docky).foregroundStyle(.secondary) }
            ForEach(Array(events)) { event in
                HStack(spacing: 8) {
                    Circle().fill(Color(event.color)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: event.title).lineLimit(1)
                        Text(verbatim: CalendarWidgetView.time(event, now: now, showsDay: false))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .monospacedDigit()
        .padding(16)
        .frame(width: 260, alignment: .leading)
    }
}

struct PomodoroDetails: View {
    let service: PomodoroService

    var body: some View {
        let session = service.session
        DetailRows(
            title: PomodoroService.title(session.phase),
            subtitle: PomodoroSession.clockText(service.remaining),
            rows: [
                ("details.rounds", "\(session.completedRounds)"),
                ("details.focusToday", Duration.seconds(session.todayTotal(now: service.now)).formatted(
                    .units(allowed: [.hours, .minutes], width: .abbreviated)
                )),
            ]
        )
    }
}

struct SkyDetails: View {
    let options: SkyOptions

    var body: some View {
        let now = Date()
        let phase = MoonPhase(at: now)
        DetailRows(
            title: options.place?.name ?? SkyText.name(phase),
            subtitle: options.place == nil ? nil : SkyText.name(phase),
            rows: Self.sunRows(options.place, now: now) + [
                ("sky.illumination", "\(Int((phase.illumination * 100).rounded())) %"),
                ("moon.full", Self.day(MoonPhase.next(0.5, after: now))),
                ("moon.new", Self.day(MoonPhase.next(0, after: now))),
            ]
        )
    }

    static func sunRows(_ place: WeatherPlace?, now: Date) -> [(label: LocalizedStringKey, value: String)] {
        guard let place else { return [] }
        let sun = SkyText.sun(place, now)
        guard case let .normal(sunrise, sunset) = sun.day else { return [] }
        return [
            ("sky.sunrise", SkyText.time(sunrise)), ("sky.sunset", SkyText.time(sunset)),
            ("sky.daylight", Duration.seconds(sun.daylight).formatted(
                .units(allowed: [.hours, .minutes], width: .abbreviated)
            )),
        ]
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// Die ganze Notiz, wenn sie nicht auf die Kachel passt.
struct NoteDetails: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .lineLimit(24)
            .fixedSize(horizontal: false, vertical: true)
            .padding(16)
            .frame(width: 280, alignment: .leading)
    }
}
