import CoreGraphics
import Testing

@testable import DockyCore

@Suite struct SpaceReservationTests {
    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)

    @Test func allowedAreaLosesTheStrip() {
        let strips = [SpaceReservation.Strip(position: .bottom, inner: 70)]
        #expect(SpaceReservation.allowed(in: visible, strips: strips) == CGRect(x: 0, y: 70, width: 1440, height: 805))
    }

    @Test func stripsOnAllEdgesCombine() {
        let strips: [SpaceReservation.Strip] = [
            .init(position: .top, inner: 800), .init(position: .left, inner: 50), .init(position: .right, inner: 1400),
        ]
        #expect(SpaceReservation.allowed(in: visible, strips: strips) == CGRect(x: 50, y: 0, width: 1350, height: 800))
    }

    @Test func stripUsesTheInnerEdgeOfTheFrame() {
        let frame = CGRect(x: 100, y: 8, width: 600, height: 64)
        #expect(SpaceReservation.Strip(position: .bottom, frame: frame).inner == 72)
        #expect(SpaceReservation.Strip(position: .right, frame: frame).inner == 100)
    }

    @Test func maximizedWindowIsShrunkAtTheBottom() {
        let allowed = SpaceReservation.allowed(in: visible, strips: [.init(position: .bottom, inner: 70)])
        let result = SpaceReservation.fit(visible, allowed: allowed, visible: visible)
        #expect(result == CGRect(x: 0, y: 70, width: 1440, height: 805))
    }

    @Test func windowAboveTheStripStaysUntouched() {
        let allowed = SpaceReservation.allowed(in: visible, strips: [.init(position: .bottom, inner: 70)])
        #expect(SpaceReservation.fit(CGRect(x: 100, y: 200, width: 600, height: 400), allowed: allowed, visible: visible) == nil)
    }

    @Test func windowIsShrunkOnlyOnTheSideOfTheStrip() {
        let allowed = SpaceReservation.allowed(in: visible, strips: [.init(position: .left, inner: 60)])
        let result = SpaceReservation.fit(CGRect(x: 0, y: 100, width: 800, height: 500), allowed: allowed, visible: visible)
        #expect(result == CGRect(x: 60, y: 100, width: 740, height: 500))
    }

    @Test func windowThatWouldBecomeTooSmallStaysUntouched() {
        let allowed = SpaceReservation.allowed(in: visible, strips: [.init(position: .bottom, inner: 70)])
        #expect(SpaceReservation.fit(CGRect(x: 100, y: 0, width: 600, height: 120), allowed: allowed, visible: visible) == nil)
    }

    @Test func windowOnAnotherScreenStaysUntouched() {
        let allowed = SpaceReservation.allowed(in: visible, strips: [.init(position: .bottom, inner: 70)])
        #expect(SpaceReservation.fit(CGRect(x: 1600, y: 0, width: 800, height: 600), allowed: allowed, visible: visible) == nil)
    }

    @Test func noStripsMeansNothingToDo() {
        #expect(SpaceReservation.fit(visible, allowed: visible, visible: visible) == nil)
    }
}
