import Foundation
import Testing
@testable import DockyCore

struct CountdownTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func runsPausesAndEndsOnce() {
        var c = Countdown()
        c.start(minutes: 5, now: start)
        #expect(c.progress(now: start.addingTimeInterval(150)) == 0.5)
        c.togglePause(now: start.addingTimeInterval(100))
        #expect(c.timer == .paused(remaining: 200))
        c.togglePause(now: start.addingTimeInterval(1000))
        let early = c.advance(now: start.addingTimeInterval(1199))
        let done = c.advance(now: start.addingTimeInterval(1200))
        let again = c.advance(now: start.addingTimeInterval(1300))
        #expect(!early && done && !again)
        #expect(!c.isActive)
    }

    @Test func clampsAndCancels() throws {
        var c = Countdown()
        c.customMinutes = 0
        #expect(c.customMinutes == 1)
        c.start(minutes: 100_000, now: start)
        #expect(c.duration == 36_000)
        c.cancel()
        #expect(c.remaining(now: start) == 0)
        #expect(try JSONDecoder().decode(Countdown.self, from: JSONEncoder().encode(c)) == c)
    }
}
