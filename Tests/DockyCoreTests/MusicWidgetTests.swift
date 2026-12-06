import Foundation
import Testing
@testable import DockyCore

struct MusicWidgetTests {
    private func command(_ x: CGFloat, _ y: CGFloat, _ style: MusicStyle = .player, duration: TimeInterval = 200) -> MusicCommand? {
        MusicWidgetGeometry.command(at: CGPoint(x: x, y: y), style: style, duration: duration)
    }

    @Test func playerButtons() {
        #expect(command(1.35, 0.4) == .previous)
        #expect(command(1.95, 0.4) == .playPause)
        #expect(command(2.5, 0.4) == .next)
        #expect(command(0.5, 0.5) == nil)
    }

    @Test func playerSeek() {
        guard case let .seek(middle) = command(1.95, 0.8) else {
            Issue.record("kein Sprung")
            return
        }
        #expect(abs(middle - 100) < 0.01)
        #expect(command(1.05, 0.9) == .seek(0))
        #expect(command(2.85, 0.75) == .seek(200))
        #expect(command(1.95, 0.8, duration: 0) == nil)
    }

    @Test func smallStylesToggle() {
        for style in MusicStyle.allCases where style != .player && style != .vinyl {
            #expect(command(0.5, 0.5, style) == .playPause)
        }
    }

    @Test func vinylButtons() {
        #expect(command(0.88, 0.5, .vinyl) == .previous)
        #expect(command(1.5, 0.5, .vinyl) == .playPause)
        #expect(command(2.12, 0.5, .vinyl) == .next)
        #expect(command(2.12, 0.05, .vinyl) == .playPause)
    }

    @Test func buttonsAndSeekDoNotOverlap() {
        for button in MusicWidgetGeometry.buttons {
            #expect(!button.intersects(MusicWidgetGeometry.seekArea))
        }
    }

    @Test(arguments: [(0.0, "0:00"), (187.9, "3:07"), (3723, "1:02:03"), (-5, "0:00")])
    func times(seconds: Double, text: String) {
        #expect(MusicWidgetGeometry.timeText(seconds) == text)
    }

    @Test func idleWidgetIsSmallAndRoundTrips() throws {
        let widget = DockWidget.music(MusicOptions(style: .player))
        #expect(widget.widthFactor == 3)
        let entry = DockEntry(.item(DockItem(kind: .widget(widget))))
        #expect(entry.widthFactor(hasTrack: false) == 1)
        #expect(entry.widthFactor(hasTrack: true) == 3)
        // Im senkrechten Dock bleibt die Breite, damit alle Widgets bündig stehen.
        #expect(entry.widthFactor(hasTrack: false, isVertical: true) == 3)
        #expect(DockEntry(.item(DockItem(kind: .separator))).widthFactor(hasTrack: true) == nil)
        let item = DockItem(kind: .widget(widget))
        #expect(try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item)) == item)
    }
}

@Suite struct SpinClockTests {
    @Test func turnsOnlyWhilePlayingAndKeepsItsAngle() {
        let start = Date(timeIntervalSinceReferenceDate: 1000)
        var clock = SpinClock()
        #expect(clock.seconds(at: start) == 0)
        clock.set(playing: true, at: start)
        // Eine Wiederholung setzt nichts zurück.
        clock.set(playing: true, at: start + 2)
        #expect(clock.seconds(at: start + 3) == 3)
        clock.set(playing: false, at: start + 3)
        #expect(clock.seconds(at: start + 10) == 3)
        clock.set(playing: true, at: start + 10)
        #expect(clock.seconds(at: start + 11) == 4)
    }
}
