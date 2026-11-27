import Foundation
import Testing
@testable import DockyCore

struct NoticeTests {
    private let settings = NoticeSettings()

    private func messages(_ a: BatteryState, _ b: BatteryState) -> [Notice.Message] {
        NoticeRules.battery(from: a, to: b, settings: settings).map(\.message)
    }

    @Test func batteryTransitions() {
        #expect(messages(.init(percent: 50, onPower: false), .init(percent: 50, onPower: true)) == [.charging(percent: 50)])
        #expect(messages(.init(percent: 99, onPower: true), .init(percent: 100, onPower: true)) == [.full])
        #expect(messages(.init(percent: 100, onPower: true), .init(percent: 100, onPower: true)).isEmpty)
        #expect(messages(.init(percent: 21, onPower: false), .init(percent: 20, onPower: false)) == [.lowBattery(percent: 20)])
        #expect(messages(.init(percent: 20, onPower: false), .init(percent: 19, onPower: false)).isEmpty)
        #expect(messages(.init(percent: 11, onPower: false), .init(percent: 9, onPower: false)) == [.lowBattery(percent: 9)])
    }

    @Test func queueShowsOneAfterAnother() {
        var q = NoticeQueue()
        let a = Notice(.network, .offline), b = Notice(.battery, .full)
        q.add(a, now: 0, duration: 4)
        q.add(a, now: 1, duration: 4)
        q.add(b, now: 1, duration: 4)
        #expect(q.current == a)
        q.advance(now: 4, duration: 4)
        #expect(q.current == b)
        q.dismiss(now: 5, duration: 4)
        #expect(q.current == nil)
    }

    @Test func accessoriesWarnOnce() {
        var warned: Set<String> = []
        #expect(NoticeRules.accessories(["Maus": 15], warned: &warned, threshold: 20).count == 1)
        #expect(NoticeRules.accessories(["Maus": 14], warned: &warned, threshold: 20).isEmpty)
        #expect(NoticeRules.accessories(["Maus": 23], warned: &warned, threshold: 20).isEmpty)
        #expect(NoticeRules.accessories(["Maus": 18], warned: &warned, threshold: 20).isEmpty)
        _ = NoticeRules.accessories(["Maus": 80], warned: &warned, threshold: 20)
        #expect(NoticeRules.accessories(["Maus": 18], warned: &warned, threshold: 20).count == 1)
    }

    @Test func eventsWithinLead() {
        let now = Date(timeIntervalSince1970: 1000)
        func event(_ id: String, _ seconds: TimeInterval, allDay: Bool = false) -> CalendarEvent {
            CalendarEvent(id: id, title: id, start: now + seconds, end: now + seconds + 60, isAllDay: allDay)
        }
        var warned: Set<String> = []
        let list = [event("bald", 301), event("spät", 3600), event("war", -10), event("tag", 60, allDay: true)]
        let first = NoticeRules.events(list, now: now, leadMinutes: 10, warned: &warned)
        #expect(first.map(\.message) == [.event(title: "bald", minutes: 6)])
        #expect(NoticeRules.events(list, now: now, leadMinutes: 10, warned: &warned).isEmpty)
    }

    @Test func downloadsReportOnlyNewFiles() {
        var known: Set<String>?
        let a = URL(filePath: "/d/a"), b = URL(filePath: "/d/b")
        #expect(NoticeRules.downloads([a], known: &known).isEmpty)
        #expect(NoticeRules.downloads([b, a], known: &known).map(\.message) == [.download(name: "b", path: "/d/b")])
        #expect(NoticeRules.downloads([b], known: &known).isEmpty)
    }

    @Test func settingsTolerateUnknownKinds() throws {
        let json = #"{"enabled": ["battery", "fax"], "duration": 99}"#
        let loaded = try JSONDecoder().decode(NoticeSettings.self, from: Data(json.utf8))
        #expect(loaded.enabled == [.battery])
        #expect(loaded.duration == 15)
    }
}
