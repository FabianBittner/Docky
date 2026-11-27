import Foundation
import Testing
@testable import DockyCore

struct CalendarTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        c.firstWeekday = 2
        return c
    }

    private func date(_ day: Int, _ hour: Int = 12, month: Int = 11) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func event(_ id: String, _ start: Date, _ end: Date, allDay: Bool = false, in cal: String = "a") -> CalendarEvent {
        CalendarEvent(id: id, title: id, start: start, end: end, isAllDay: allDay, calendarID: cal)
    }

    @Test func monthGridStartsOnFirstWeekday() {
        // Der 1. November 2026 ist ein Sonntag.
        let grid = CalendarLogic.monthGrid(containing: date(15), calendar: calendar)
        #expect(grid.first == [nil, nil, nil, nil, nil, nil, 1])
        #expect(grid.count == 6)
        #expect(grid.last == [30, nil, nil, nil, nil, nil, nil])
        var sunday = calendar
        sunday.firstWeekday = 1
        #expect(CalendarLogic.monthGrid(containing: date(15), calendar: sunday).first?.first == 1)
        #expect(CalendarLogic.weekdaySymbols(calendar: calendar).count == 7)
    }

    @Test func upcomingFiltersAndSorts() {
        let events = [
            event("später", date(27, 18), date(27, 19)),
            event("vorbei", date(27, 8), date(27, 9)),
            event("läuft", date(27, 11), date(27, 13)),
            event("ganztags", date(27, 0), date(28, 0), allDay: true),
            event("morgen", date(28, 9), date(28, 10)),
            event("versteckt", date(27, 15), date(27, 16), in: "b"),
        ]
        let list = CalendarLogic.upcoming(events, now: date(27), hidden: ["b"], calendar: calendar)
        #expect(list.map(\.id) == ["ganztags", "läuft", "später", "morgen"])
        let today = CalendarLogic.today(events, now: date(27), hidden: ["b"], calendar: calendar)
        #expect(today.map(\.id) == ["ganztags", "läuft", "später"])
    }

    @Test func progressCountsDays() {
        #expect(CalendarLogic.progress(.month, date: date(27), calendar: calendar) == (27, 30))
        #expect(CalendarLogic.progress(.year, date: date(31, month: 12), calendar: calendar) == (365, 365))
        #expect(CalendarLogic.progress(.year, date: date(1, month: 1), calendar: calendar) == (1, 365))
    }

    @Test func dotColumnsFillTheArea() {
        #expect(CalendarLogic.dotColumns(count: 30, aspect: 2.5) == 9)
        #expect(CalendarLogic.dotColumns(count: 0, aspect: 2) == 1)
        #expect(CalendarLogic.dotColumns(count: 2, aspect: 100) == 2)
    }

    @Test func onlyEventStylesNeedPermission() {
        #expect(CalendarStyle.allCases.filter(\.needsEvents) == [.events, .agenda, .today, .split])
    }

    @Test func widgetRoundTrip() throws {
        let item = DockItem(kind: .widget(.calendar(CalendarOptions(style: .split, hiddenCalendars: ["x"], dots: .year))))
        let data = try JSONEncoder().encode(item)
        #expect(try JSONDecoder().decode(DockItem.self, from: data) == item)
    }
}
