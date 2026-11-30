import Foundation
import Testing
@testable import DockyCore

@Suite struct DockVisibilityTests {
    private let edge = DockVisibility.Input(atEdge: true)
    private let inside = DockVisibility.Input(inKeepArea: true)
    private let outside = DockVisibility.Input()

    private func shown() -> DockVisibility {
        var dock = DockVisibility()
        dock.update(edge, now: 0)
        dock.update(edge, now: 1)
        return dock
    }

    @Test func showsAfterDwellingAtEdge() {
        var dock = DockVisibility()
        dock.update(edge, now: 0)
        #expect(!dock.isVisible)
        #expect(dock.nextDeadline == DockVisibility.showDelay)
        dock.update(edge, now: DockVisibility.showDelay)
        #expect(dock.isVisible)
    }

    @Test func briefEdgeTouchDoesNothing() {
        var dock = DockVisibility()
        dock.update(edge, now: 0)
        dock.update(outside, now: 0.05)
        dock.update(edge, now: 1)
        #expect(!dock.isVisible)
    }

    @Test func hidesAfterLeaving() {
        var dock = shown()
        dock.update(outside, now: 2)
        #expect(dock.isVisible)
        dock.update(outside, now: 2 + DockVisibility.hideDelay)
        #expect(!dock.isVisible)
        #expect(dock.nextDeadline == nil)
    }

    @Test func returningCancelsHiding() {
        var dock = shown()
        dock.update(outside, now: 2)
        dock.update(inside, now: 2.1)
        dock.update(outside, now: 5)
        #expect(dock.isVisible)
    }

    @Test func staysWhileHeld() {
        var dock = shown()
        dock.update(.init(isHeld: true), now: 2)
        dock.update(.init(isHeld: true), now: 60)
        #expect(dock.isVisible)
        dock.update(outside, now: 61)
        dock.update(outside, now: 62)
        #expect(!dock.isVisible)
    }

    @Test func blockedHidesAndPreventsShowing() {
        var dock = shown()
        dock.update(.init(atEdge: true, isHeld: true, isBlocked: true), now: 2)
        #expect(!dock.isVisible)
        dock.toggle(.init(isBlocked: true))
        #expect(!dock.isVisible)
    }

    @Test func hotKeyShowsUntilPointerVisitedAndLeft() {
        var dock = DockVisibility()
        dock.toggle(outside)
        dock.update(outside, now: 60)
        #expect(dock.isVisible)
        dock.update(inside, now: 61)
        dock.update(outside, now: 62)
        dock.update(outside, now: 63)
        #expect(!dock.isVisible)
    }

    @Test func hotKeyHidesAndEdgeNeedsToBeLeftFirst() {
        var dock = shown()
        dock.toggle(edge)
        #expect(!dock.isVisible)
        dock.update(edge, now: 2)
        dock.update(edge, now: 3)
        #expect(!dock.isVisible)
        dock.update(outside, now: 4)
        dock.update(edge, now: 5)
        dock.update(edge, now: 6)
        #expect(dock.isVisible)
    }

    @Test func longerDelayAtSharedEdges() {
        let shared = DockVisibility.Input(atEdge: true, showDelay: DockVisibility.longShowDelay)
        var dock = DockVisibility()
        dock.update(shared, now: 0)
        dock.update(shared, now: DockVisibility.showDelay + 0.05)
        #expect(!dock.isVisible)
        dock.update(shared, now: DockVisibility.longShowDelay)
        #expect(dock.isVisible)
    }

    @Test func crossingBelowTheDelayShowsNothing() {
        let shared = DockVisibility.Input(atEdge: true, showDelay: DockVisibility.longShowDelay)
        var dock = DockVisibility()
        dock.update(shared, now: 0)
        dock.update(outside, now: DockVisibility.longShowDelay - 0.05)
        dock.update(shared, now: 1)
        #expect(!dock.isVisible)
        #expect(dock.nextDeadline == 1 + DockVisibility.longShowDelay)
    }

    @Test func changedDelayRestartsTheDeadline() {
        let shared = DockVisibility.Input(atEdge: true, showDelay: DockVisibility.longShowDelay)
        var dock = DockVisibility()
        dock.update(edge, now: 0)
        dock.update(shared, now: 0.08)
        #expect(dock.nextDeadline == 0.08 + DockVisibility.longShowDelay)
        dock.update(shared, now: 0.2)
        #expect(!dock.isVisible)
        dock.update(edge, now: 0.4)
        #expect(!dock.isVisible)
        #expect(dock.nextDeadline == 0.4 + DockVisibility.showDelay)
        dock.update(edge, now: 0.6)
        #expect(dock.isVisible)
    }
}

struct DockCoverTests {
    let dock = CGRect(x: 100, y: 800, width: 600, height: 80)

    @Test func overlappingNormalWindowCoversTheDock() {
        let window = CGRect(x: 0, y: 500, width: 400, height: 400)
        #expect(DockGeometry.isCovered(dock, by: [(window, 0, 1)]))
    }

    @Test func otherLayersInvisibleAndTouchingWindowsDoNotCount() {
        let over = CGRect(x: 0, y: 0, width: 2000, height: 2000)
        let touching = CGRect(x: 100, y: 400, width: 600, height: 400)
        #expect(!DockGeometry.isCovered(dock, by: [(over, 25, 1), (over, 0, 0), (touching, 0, 1)]))
    }
}
