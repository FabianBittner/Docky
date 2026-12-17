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
                    Rectangle().fill(.instrument(.line)).frame(width: 1).padding(.vertical, size * 0.14)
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

    private func text(
        _ string: String, _ role: TypeRole = .caption, _ weight: Font.Weight = .semibold,
        color: ColorRole = .ink
    ) -> some View {
        Text(verbatim: string)
            .font(InstrumentFont.text(role, tile: size, weight: weight))
            .foregroundStyle(.instrument(color))
    }

    private func dateFace(_ now: Date) -> some View {
        // Ohne Signal: Die ganze Tafel ist heute, es gibt nichts hervorzuheben.
        VStack(spacing: Spacing.hair.points(tile: size)) {
            InstrumentLabel(now.formatted(.dateTime.weekday(.abbreviated)), tile: size)
            BoardDigits(
                text: now.formatted(.dateTime.day()).filter(\.isNumber),
                card: CGSize(width: size * 0.29, height: size * 0.44), fontSize: size * 0.36
            )
            InstrumentLabel(now.formatted(.dateTime.month(.abbreviated)), tile: size)
        }
    }

    private func month(_ now: Date, _ calendar: Calendar) -> some View {
        let grid = CalendarLogic.monthGrid(containing: now, calendar: calendar)
        let today = calendar.component(.day, from: now)
        let header = CalendarLogic.weekdaySymbols(calendar: calendar).map {
            CellGrid.Cell(state: .header, text: $0)
        }
        let days = grid.flatMap { $0 }.map { day -> CellGrid.Cell in
            guard let day else { return CellGrid.Cell(state: .blank) }
            return CellGrid.Cell(
                state: Signal.calendar(day: day, today: today) ? .signal : .plain, text: String(day)
            )
        }
        let cells = header + days
        return CellGrid(
            cells: cells, layout: CellLayout(count: cells.count, columns: 7), square: false,
            fontSize: size * 0.11
        )
        .frame(width: size * 2.6, height: size * 0.84)
        .accessibilityLabel(Text(verbatim: now.formatted(date: .complete, time: .omitted)))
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
                text(Self.time(event, now: now, showsDay: true), .label, color: .secondaryInk).monospacedDigit()
                text(event.title)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    text(event.title)
                    text(Self.time(event, now: now, showsDay: false), .label, color: .secondaryInk).monospacedDigit()
                }
            }
        }
        .frame(height: size * (showsDay ? 0.2 : 0.37))
    }

    static func time(_ event: CalendarEvent, now: Date, showsDay: Bool) -> String {
        let isToday = Calendar.current.isDate(max(event.start, now), inSameDayAs: now)
        let kind = CalendarLogic.clock(event, now: now, calendar: .current)
        let clock = switch kind {
        case .allDay: String(localized: "calendar.allDay", bundle: .docky)
        case let .from(start): start.formatted(date: .omitted, time: .shortened)
        case let .until(end):
            String(localized: "calendar.until \(end.formatted(date: .omitted, time: .shortened))", bundle: .docky)
        }
        if isToday { return clock }
        let day = max(event.start, now).formatted(.dateTime.weekday(.abbreviated))
        return showsDay ? "\(day) \(kind == .allDay ? "" : clock)" : "\(day) · \(clock)"
    }

    private func today(_ now: Date, _ calendar: Calendar) -> some View {
        let events = CalendarLogic.today(
            service?.events ?? Self.sample(now), now: now, hidden: options.hiddenCalendars, calendar: calendar
        )
        return VStack(alignment: .leading, spacing: size * 0.03) {
            HStack {
                InstrumentLabel(String(localized: "calendar.today", bundle: .docky), tile: size)
                Spacer()
                InstrumentDigits("\(events.count)", tile: size, role: .caption, weight: .bold)
            }
            if let next = events.first {
                row(next, now: now, showsDay: false)
            } else {
                text(String(localized: "calendar.none", bundle: .docky), color: .secondaryInk)
            }
        }
        .padding(.horizontal, size * 0.14)
    }

    private var empty: some View {
        text(String(localized: "calendar.none", bundle: .docky), color: .secondaryInk)
            .frame(maxWidth: .infinity)
    }

    private func dots(_ now: Date, _ calendar: Calendar) -> some View {
        let progress = CalendarLogic.progress(options.dots, date: now, calendar: calendar)
        let area = CGSize(width: size * 2.75, height: size * 0.6)
        // `done` zählt heute mit, die Zelle davor ist also heute.
        let cells = (0..<progress.total).map { index -> CellGrid.Cell in
            if Signal.calendar(day: index + 1, today: progress.done) { return CellGrid.Cell(state: .signal) }
            return CellGrid.Cell(state: index < progress.done ? .on : .off)
        }
        return VStack(spacing: size * 0.04) {
            CellGrid(cells: cells, layout: CellLayout(count: progress.total, aspect: area.width / area.height))
                .frame(width: area.width, height: area.height)
            InstrumentDigits(
                "\(progress.done) / \(progress.total)", tile: size, role: .label, color: .secondaryInk
            )
        }
    }

    private func hint(_ access: CalendarService.Access) -> some View {
        VStack(spacing: size * 0.04) {
            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: size * 0.3))
            if options.style.widthFactor > 1 {
                text(String(localized: access == .denied ? "calendar.denied" : "calendar.allow", bundle: .docky), .label)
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
