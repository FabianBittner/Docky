import DockyCore
import SwiftUI

struct CalendarWidgetView: View {
    let options: CalendarOptions
    let size: CGFloat
    /// `nil` in der Vorschau.
    let service: CalendarService?
    let isActive: Bool

    var body: some View {
        Group {
            if isActive {
                TimelineView(.everyMinute) { content(now: $0.date) }
            } else {
                content(now: Date())
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        let calendar = Calendar.current
        if options.style.needsEvents, let service, service.access != .granted {
            hint(service.access)
        } else {
            switch options.style {
            case .date: dateFace(now)
            case .month: month(now, calendar)
            case .events: list(upcoming(now), now: now, showsDay: false)
            case .agenda: list(upcoming(now), now: now, showsDay: true)
            case .today: today(now, calendar)
            case .split:
                HStack(spacing: size * 0.06) {
                    dateFace(now).frame(width: size * 0.85)
                    Rectangle().fill(.primary.opacity(0.15)).frame(width: 1).padding(.vertical, size * 0.14)
                    list(upcoming(now), now: now, showsDay: false)
                }
            case .dots: dots(now, calendar)
            }
        }
    }

    private func upcoming(_ now: Date) -> [CalendarEvent] {
        CalendarLogic.upcoming(
            service?.events ?? Self.sample(now), now: now, hidden: options.hiddenCalendars, calendar: .current
        )
    }

    private func text(_ string: String, _ scale: CGFloat, _ weight: Font.Weight = .semibold) -> some View {
        Text(verbatim: string).font(.system(size: size * scale, weight: weight, design: .rounded))
    }

    private func dateFace(_ now: Date) -> some View {
        VStack(spacing: -size * 0.02) {
            text(now.formatted(.dateTime.weekday(.abbreviated)).uppercased(), 0.16, .bold).foregroundStyle(.red)
            text(now.formatted(.dateTime.day()), 0.42, .bold).monospacedDigit()
            text(now.formatted(.dateTime.month(.abbreviated)), 0.15).opacity(0.65)
        }
    }

    private func month(_ now: Date, _ calendar: Calendar) -> some View {
        let grid = CalendarLogic.monthGrid(containing: now, calendar: calendar)
        let today = calendar.component(.day, from: now)
        let cell = CGSize(width: size * 0.2, height: size * 0.8 / CGFloat(grid.count + 1))
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(CalendarLogic.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) {
                    text($0.element, 0.1, .bold).opacity(0.55).frame(width: cell.width, height: cell.height)
                }
            }
            ForEach(Array(grid.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                        text(day.map(String.init) ?? "", 0.105, day == today ? .heavy : .medium)
                            .monospacedDigit()
                            .frame(width: cell.width, height: cell.height)
                            .background { if day == today { Capsule().fill(.red.opacity(0.85)).padding(.horizontal, size * 0.012) } }
                    }
                }
            }
        }
    }

    @ViewBuilder private func list(_ events: [CalendarEvent], now: Date, showsDay: Bool) -> some View {
        if events.isEmpty {
            empty
        } else {
            VStack(alignment: .leading, spacing: size * 0.04) {
                ForEach(events.prefix(showsDay ? 3 : 2)) { row($0, now: now, showsDay: showsDay) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, size * 0.12)
        }
    }

    private func row(_ event: CalendarEvent, now: Date, showsDay: Bool) -> some View {
        HStack(spacing: size * 0.06) {
            Capsule().fill(Color(event.color)).frame(width: size * 0.05)
            if showsDay {
                text(Self.time(event, now: now, showsDay: true), 0.15).opacity(0.65).monospacedDigit()
                text(event.title, 0.17)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    text(event.title, 0.18)
                    text(Self.time(event, now: now, showsDay: false), 0.14).opacity(0.65).monospacedDigit()
                }
            }
        }
        .frame(height: size * (showsDay ? 0.2 : 0.37))
    }

    static func time(_ event: CalendarEvent, now: Date, showsDay: Bool) -> String {
        let isToday = Calendar.current.isDate(max(event.start, now), inSameDayAs: now)
        let clock = event.isAllDay
            ? String(localized: "calendar.allDay", bundle: .docky)
            : event.start.formatted(date: .omitted, time: .shortened)
        if isToday { return clock }
        let day = max(event.start, now).formatted(.dateTime.weekday(.abbreviated))
        return showsDay ? "\(day) \(event.isAllDay ? "" : clock)" : "\(day) · \(clock)"
    }

    private func today(_ now: Date, _ calendar: Calendar) -> some View {
        let events = CalendarLogic.today(
            service?.events ?? Self.sample(now), now: now, hidden: options.hiddenCalendars, calendar: calendar
        )
        return VStack(alignment: .leading, spacing: size * 0.03) {
            HStack {
                text(String(localized: "calendar.today", bundle: .docky), 0.17, .bold).foregroundStyle(.red)
                Spacer()
                text("\(events.count)", 0.17, .bold).opacity(0.65)
            }
            if let next = events.first {
                row(next, now: now, showsDay: false)
            } else {
                text(String(localized: "calendar.none", bundle: .docky), 0.16).opacity(0.65)
            }
        }
        .padding(.horizontal, size * 0.14)
    }

    private var empty: some View {
        text(String(localized: "calendar.none", bundle: .docky), 0.17)
            .opacity(0.65)
            .frame(maxWidth: .infinity)
    }

    private func dots(_ now: Date, _ calendar: Calendar) -> some View {
        let progress = CalendarLogic.progress(options.dots, date: now, calendar: calendar)
        let area = CGSize(width: size * 2.15, height: size * 0.6)
        let columns = CalendarLogic.dotColumns(count: progress.total, aspect: area.width / area.height)
        let rows = max(1, (progress.total + columns - 1) / columns)
        return VStack(spacing: size * 0.04) {
            Canvas { context, canvas in
                let step = min(canvas.width / CGFloat(columns), canvas.height / CGFloat(rows))
                let left = (canvas.width - step * CGFloat(columns)) / 2
                for index in 0..<progress.total {
                    let rect = CGRect(
                        x: left + CGFloat(index % columns) * step, y: CGFloat(index / columns) * step,
                        width: step, height: step
                    ).insetBy(dx: step * 0.16, dy: step * 0.16)
                    let shading: GraphicsContext.Shading = index == progress.done - 1
                        ? .color(.red)
                        : .style(.primary.opacity(index < progress.done ? 0.9 : 0.2))
                    context.fill(Path(ellipseIn: rect), with: shading)
                }
            }
            .frame(width: area.width, height: area.height)
            text("\(progress.done) / \(progress.total)", 0.14).opacity(0.65).monospacedDigit()
        }
    }

    private func hint(_ access: CalendarService.Access) -> some View {
        VStack(spacing: size * 0.04) {
            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: size * 0.3))
            if options.style.widthFactor > 1 {
                text(String(localized: access == .denied ? "calendar.denied" : "calendar.allow", bundle: .docky), 0.15)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, size * 0.08)
    }

    /// Beispieltermine für die Galerie.
    static func sample(_ now: Date) -> [CalendarEvent] {
        [("calendar.sample.one", 1.0, 0xFF9F0A), ("calendar.sample.two", 3.0, 0x30D158), ("calendar.sample.three", 26.0, 0x3478F6)]
            .map { key, hours, color in
                let start = now.addingTimeInterval(hours * 3600)
                return CalendarEvent(
                    id: key, title: Bundle.docky.localizedString(forKey: key, value: nil, table: nil),
                    start: start, end: start.addingTimeInterval(3600), color: RGBA(hex: color)
                )
            }
    }
}
