import Foundation
import Testing
@testable import DockyCore

/// 2026-11-26 15:05:00 UTC, ein Donnerstag.
private let date = Date(timeIntervalSince1970: 1_795_705_500)

struct ClockWidgetTests {
    @Test func twentyFourHours() {
        let face = ClockFace(
            date: date, options: ClockOptions(uses24Hour: true, timeZone: "UTC"),
            locale: Locale(identifier: "de_DE")
        )
        #expect(face.time == "15:05")
        #expect(face.period == nil)
        #expect(face.day == "26")
        #expect(face.weekday.hasPrefix("Do"))
        #expect(face.minuteAngle == 30)
        #expect(face.hourAngle == 92.5)
    }

    @Test func dateFollowsTheLanguage() {
        func text(_ locale: String) -> String {
            ClockFace(date: date, options: ClockOptions(timeZone: "UTC"), locale: Locale(identifier: locale)).dateText
        }
        #expect(text("en_US") == "Thu, Nov 26")
        #expect(text("en_GB") == "Thu 26 Nov" || text("en_GB") == "Thu, 26 Nov")
        #expect(text("de_DE").contains("26. Nov"))
    }

    @Test(arguments: [(0.0, "12", "AM"), (12.0, "12", "PM"), (23.0, "11", "PM")])
    func twelveHours(hoursAfterMidnight: Double, hour: String, period: String) {
        let midnight = Date(timeIntervalSince1970: 1_795_651_200)
        let face = ClockFace(
            date: midnight + hoursAfterMidnight * 3600,
            options: ClockOptions(uses24Hour: false, timeZone: "UTC"),
            locale: Locale(identifier: "en_US")
        )
        #expect(face.hour == hour)
        #expect(face.period == period)
    }

    @Test func hourFormatFollowsLocaleUnlessSet() {
        let options = ClockOptions(timeZone: "UTC")
        #expect(ClockFace(date: date, options: options, locale: Locale(identifier: "de_DE")).period == nil)
        #expect(ClockFace(date: date, options: options, locale: Locale(identifier: "en_US")).period == "PM")
    }

    @Test func timeZoneShiftsTimeAndNamesCity() {
        let face = ClockFace(
            date: date, options: ClockOptions(uses24Hour: true, timeZone: "America/New_York")
        )
        #expect(face.time == "10:05")
        #expect(face.city == "New York")
        #expect(ClockFace(date: date, options: ClockOptions(timeZone: "Unsinn")).city == nil)
    }

    @Test func optionsSurviveAndTolerateGarbage() throws {
        let item = DockItem(kind: .widget(.clock(ClockOptions(
            style: .flip, uses24Hour: false, showsDate: false, timeZone: "Asia/Tokyo"
        ))))
        let decoded = try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item))
        #expect(decoded == item)
        let broken = #"{"id":"\#(UUID().uuidString)","type":"widget","widget":"clock","options":{"style":"neu","showsDate":false}}"#
        let tolerant = try JSONDecoder().decode(DockItem.self, from: Data(broken.utf8))
        #expect(tolerant.kind == .widget(.clock(ClockOptions(showsDate: false))))
    }

    @Test func widgetsAreWider() {
        let layout = DockLayout(
            widthFactors: [1, nil, 2], iconSize: 50, maxLength: 1000, autoFit: true
        )
        #expect(layout.frames.map(\.width) == [50, 12, 100])
        let squeezed = DockLayout(widthFactors: [1, 3], iconSize: 100, maxLength: 228, autoFit: true)
        #expect(squeezed.iconSize == 50)
        #expect(squeezed.size.width == 228)
    }
}
