import Foundation
import Testing
@testable import DockyCore

private func calendar(_ zone: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

struct DayCountTests {
    private let berlin = calendar("Europe/Berlin")

    private func days(_ day: CalendarDay, yearly: Bool = false, now: String) -> Int? {
        DayCount(DayCountOptions(day: day, repeatsYearly: yearly), now: date(now), calendar: berlin)?.days
    }

    @Test func countsCalendarDays() {
        let christmas = CalendarDay(year: 2026, month: 12, day: 24)
        #expect(days(christmas, now: "2026-12-17T22:59:00Z") == 7)
        // In Berlin hat der nächste Tag schon begonnen.
        #expect(days(christmas, now: "2026-12-17T23:01:00Z") == 6)
        #expect(days(christmas, now: "2026-12-24T20:00:00Z") == 0)
        #expect(days(christmas, now: "2026-12-26T10:00:00Z") == -2)
    }

    /// Die Nacht der Umstellung hat nur 23 Stunden.
    @Test func daylightSavingDoesNotLoseADay() {
        #expect(days(CalendarDay(year: 2026, month: 3, day: 30), now: "2026-03-28T12:00:00Z") == 2)
    }

    @Test func yearlyMovesOnAfterTheDay() {
        let birthday = CalendarDay(year: 1978, month: 5, day: 4)
        #expect(days(birthday, yearly: true, now: "2026-05-04T12:00:00Z") == 0)
        #expect(days(birthday, yearly: true, now: "2026-05-05T12:00:00Z") == 364)
    }

    @Test func leapDayFallsOnThe28th() {
        let leap = CalendarDay(year: 2024, month: 2, day: 29)
        #expect(days(leap, yearly: true, now: "2026-02-27T12:00:00Z") == 1)
        #expect(days(leap, yearly: true, now: "2028-02-28T12:00:00Z") == 1)
    }

    @Test func withoutDayThereIsNothingToCount() {
        #expect(DayCount(DayCountOptions(), now: Date(), calendar: berlin) == nil)
        #expect(DockWidget.dayCount(DayCountOptions()).needsSetup)
    }

    @Test func dayKeepsItsDateAcrossTimeZones() {
        let day = CalendarDay(date("2026-12-24T22:00:00Z"), calendar: berlin)
        #expect(day == CalendarDay(year: 2026, month: 12, day: 24))
        let tokyo = calendar("Asia/Tokyo")
        #expect(day.date(calendar: tokyo).map { CalendarDay($0, calendar: tokyo) } == day)
    }
}

struct SkyTests {
    private let berlin = calendar("Europe/Berlin")

    private func times(_ day: String, _ latitude: Double, _ longitude: Double, _ calendar: Calendar) -> SunTimes {
        SunTimes(on: date(day), latitude: latitude, longitude: longitude, calendar: calendar)
    }

    private func isClose(_ a: Date, _ b: String, minutes: Double) -> Bool {
        abs(a.timeIntervalSince(date(b))) <= minutes * 60
    }

    @Test func sunInBerlin() throws {
        guard case let .normal(rise, set) = times("2026-06-21T10:00:00Z", 52.52, 13.405, berlin).day
        else { throw CocoaError(.featureUnsupported) }
        // 4:43 und 21:33 Uhr Sommerzeit.
        #expect(isClose(rise, "2026-06-21T02:43:00Z", minutes: 2))
        #expect(isClose(set, "2026-06-21T19:33:00Z", minutes: 2))
    }

    /// Weit weg von Greenwich muss der Tag trotzdem stimmen.
    @Test(arguments: [("Pacific/Auckland", -36.85, 174.76), ("Pacific/Honolulu", 21.3, -157.86), ("Asia/Tokyo", 35.68, 139.69)])
    func resultBelongsToTheLocalDay(zone: String, latitude: Double, longitude: Double) throws {
        let local = calendar(zone)
        for hour in stride(from: 0, to: 24, by: 3) {
            let now = local.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: hour))!
            let sun = SunTimes(on: now, latitude: latitude, longitude: longitude, calendar: local)
            guard case let .normal(rise, set) = sun.day else { throw CocoaError(.featureUnsupported) }
            #expect(local.isDate(rise, inSameDayAs: now) && local.isDate(set, inSameDayAs: now))
            #expect(rise < set)
        }
    }

    @Test func polarDayAndNight() {
        let tromso = calendar("Europe/Oslo")
        #expect(times("2026-06-21T10:00:00Z", 69.65, 18.96, tromso).day == .polarDay)
        let winter = times("2026-12-21T10:00:00Z", 69.65, 18.96, tromso)
        #expect(winter.day == .polarNight)
        #expect(winter.progress(now: winter.noon) == nil && winter.daylight == 0)
    }

    @Test func progressOnlyByDay() throws {
        let sun = times("2026-03-20T10:00:00Z", 52.52, 13.405, berlin)
        #expect(abs(try #require(sun.progress(now: sun.noon)) - 0.5) < 0.01)
        #expect(sun.progress(now: date("2026-03-20T02:00:00Z")) == nil)
    }

    /// Zeitpunkte der Finsternisse von 2026: Dann ist genau Neu- oder Vollmond.
    @Test func knownPhases() {
        #expect(MoonPhase(at: date("2026-08-12T17:37:00Z")).name == .new)
        #expect(MoonPhase(at: date("2026-03-03T11:38:00Z")).name == .full)
        #expect(MoonPhase(at: date("2026-03-03T11:38:00Z")).illumination > 0.999)
        #expect(isClose(MoonPhase.next(0, after: date("2026-08-01T00:00:00Z")), "2026-08-12T17:37:00Z", minutes: 180))
        #expect(isClose(MoonPhase.next(0.5, after: date("2026-02-20T00:00:00Z")), "2026-03-03T11:38:00Z", minutes: 180))
    }

    @Test func nextPhaseIsAlwaysAhead() {
        var now = date("2026-01-01T00:00:00Z")
        for _ in 0..<400 {
            for target in [0, 0.5] {
                let gap = MoonPhase.next(target, after: now).timeIntervalSince(now) / 86400
                #expect(gap > 0 && gap < 31)
            }
            now += 86400 * 0.9
        }
    }

    @Test func onlyTheSunNeedsAPlace() {
        #expect(!DockWidget.sky(SkyOptions(style: .moon)).needsSetup)
        #expect(DockWidget.sky(SkyOptions(style: .both)).needsSetup)
    }
}

struct NoteAndShortcutTests {
    @Test func noteIsCapped() {
        #expect(NoteOptions(text: String(repeating: "x", count: 5000)).text.count == NoteOptions.limit)
        #expect(NoteOptions(text: " \n").isEmpty)
    }

    @Test func shortcutNames() {
        #expect(ShortcutsTool.names(from: "Zug\n\nAbend\nZug\nLicht 10\nLicht 2\n") == ["Abend", "Licht 2", "Licht 10", "Zug"])
        #expect(ShortcutsTool.run("--help").arguments == ["run", "--", "--help"])
        #expect(DockWidget.shortcut(ShortcutOptions(name: "")).needsSetup)
    }

    @Test func roundTripAndDefaults() throws {
        let widgets: [DockWidget] = [
            .dayCount(DayCountOptions(style: .wide, title: "Urlaub", day: CalendarDay(year: 2027, month: 7, day: 1), repeatsYearly: true)),
            .note(NoteOptions(style: .small, text: "Milch", color: .blue)),
            .sky(SkyOptions(style: .both, place: WeatherPlace(name: "Berlin", latitude: 52.5, longitude: 13.4))),
            .shortcut(ShortcutOptions(name: "Licht", symbol: "lightbulb.fill", color: RGBA(hex: 0xFF0000))),
        ]
        for widget in widgets {
            let item = DockItem(kind: .widget(widget))
            #expect(try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item)) == item)
            let bare = #"{"id":"\#(item.id)","type":"widget","widget":"\#(widget.kind.rawValue)","options":{"style":7}}"#
            guard case let .widget(read) = try JSONDecoder().decode(DockItem.self, from: Data(bare.utf8)).kind
            else { throw CocoaError(.coderInvalidValue) }
            #expect(read.kind == widget.kind)
        }
    }
}

struct DayChangeTests {
    /// Ohne Netz gezeigt wurde nach Mitternacht sonst das Wetter von gestern als heutiges.
    @Test func forecastDropsPastDaysAtThePlace() {
        let days = ["2026-12-16", "2026-12-17", "2026-12-18"].map { WeatherReport.Day(date: $0, code: 0, high: 5, low: 1) }
        func report(_ offset: Int?) -> WeatherReport {
            WeatherReport(
                fetched: date("2026-12-16T20:00:00Z"), temperature: 3, feelsLike: 1, humidity: 80, windSpeed: 9,
                code: 0, isDay: false, days: days, utcOffset: offset
            )
        }
        let now = date("2026-12-16T23:30:00Z")
        #expect(report(3600).daysAhead(now: now).map(\.date) == ["2026-12-17", "2026-12-18"])
        #expect(report(-18000).daysAhead(now: now).count == 3)
    }

    @Test func eventsFromEarlierDays() {
        let berlin = calendar("Europe/Berlin")
        func event(_ start: String, _ end: String) -> CalendarEvent {
            CalendarEvent(id: "a", title: "a", start: date(start), end: date(end))
        }
        let now = date("2026-12-17T10:00:00Z")
        let trip = event("2026-12-15T08:00:00Z", "2026-12-19T15:00:00Z")
        #expect(CalendarLogic.clock(trip, now: now, calendar: berlin) == .allDay)
        let ending = event("2026-12-15T08:00:00Z", "2026-12-17T15:00:00Z")
        #expect(CalendarLogic.clock(ending, now: now, calendar: berlin) == .until(ending.end))
        let today = event("2026-12-17T08:00:00Z", "2026-12-18T15:00:00Z")
        #expect(CalendarLogic.clock(today, now: now, calendar: berlin) == .from(today.start))
    }

    @Test func textLimitsAlsoHoldWhenEditing() {
        var note = NoteOptions()
        note.text = String(repeating: "x", count: 5000)
        var count = DayCountOptions()
        count.title = String(repeating: "x", count: 500)
        #expect(note.text.count == NoteOptions.limit && count.title.count == DayCountOptions.titleLimit)
    }
}
