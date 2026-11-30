import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct PomodoroTests {
    private let settings = PomodoroSettings()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    @Test func startPauseAndResumeKeepRemaining() {
        var s = PomodoroSession()
        #expect(s.remaining(settings, now: start) == 1500)
        s.perform(.startPause, settings: settings, now: start)
        s.perform(.startPause, settings: settings, now: at(10))
        #expect(s.timer == .paused(remaining: 900))
        s.perform(.startPause, settings: settings, now: at(60))
        #expect(s.remaining(settings, now: at(70)) == 300)
        #expect(s.progress(settings, now: at(75)) == 1)
    }

    @Test func fourthRoundGivesLongBreak() {
        var s = PomodoroSession()
        var now = start
        var breaks: [PomodoroPhase] = []
        for _ in 0..<4 {
            s.perform(.startPause, settings: settings, now: now)
            now.addTimeInterval(1500)
            #expect(s.advance(settings: settings, now: now) == .focus)
            breaks.append(s.phase)
            s.perform(.skip, settings: settings, now: now)
        }
        #expect(breaks == [.shortBreak, .shortBreak, .shortBreak, .longBreak])
        #expect(s.completedRounds == 4)
        #expect(s.todayTotal(now: now) == 6000)
        #expect(s.todayTotal(now: now.addingTimeInterval(86_400 * 2)) == 0)
    }

    @Test func autoStartContinuesOnlyWhenOnTime() {
        var auto = settings
        auto.autoStart = true
        var s = PomodoroSession()
        s.perform(.startPause, settings: auto, now: start)
        s.advance(settings: auto, now: at(25.5))
        #expect(s.timer == .running(until: at(30)))
        // Der Mac war lange aus: Die Pause endete längst, nichts läuft weiter.
        s.advance(settings: auto, now: at(500))
        #expect(s.timer == .idle)
        #expect(s.phase == .focus)
    }

    @Test func skipRestartStopReset() {
        var s = PomodoroSession()
        s.perform(.startPause, settings: settings, now: start)
        s.perform(.skip, settings: settings, now: at(1))
        #expect(s.phase == .shortBreak)
        #expect(s.timer == .running(until: at(6)))
        #expect(s.todayTotal(now: at(1)) == 0)
        s.perform(.restart, settings: settings, now: at(3))
        #expect(s.timer == .running(until: at(8)))
        s.perform(.stop, settings: settings, now: at(4))
        #expect(s.timer == .idle)
        #expect(s.phase == .shortBreak)
        s.perform(.reset, settings: settings, now: at(4))
        #expect(s.phase == .focus)
        #expect(s.completedRounds == 0)
    }

    @Test func sessionSurvivesEncoding() throws {
        var s = PomodoroSession()
        s.perform(.startPause, settings: settings, now: start)
        let data = try JSONEncoder().encode(s)
        #expect(try JSONDecoder().decode(PomodoroSession.self, from: data) == s)
    }

    @Test func settingsAreClamped() {
        let s = PomodoroSettings(focusMinutes: 0, rounds: 99, volume: 3)
        #expect(s.focusMinutes == 1)
        #expect(s.rounds == 12)
        #expect(s.volume == 1)
        #expect(PomodoroSession.clockText(59.2) == "1:00")
        #expect(PomodoroSession.clockText(1500) == "25:00")
    }

    @Test func buttonsAreHit() {
        let frames = PomodoroWidgetGeometry.frames(size: 50)
        #expect(frames.last!.maxX <= PomodoroStyle.controls.widthFactor * 50)
        for (command, frame) in zip(PomodoroWidgetGeometry.buttons, frames) {
            let point = CGPoint(x: frame.midX, y: frame.midY)
            #expect(PomodoroWidgetGeometry.command(at: point, style: .controls, size: 50) == command)
        }
        #expect(PomodoroWidgetGeometry.command(at: .zero, style: .controls, size: 50) == nil)
        #expect(PomodoroWidgetGeometry.command(at: .zero, style: .ring, size: 50) == .startPause)
    }
}
