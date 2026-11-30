import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

@Suite struct FloatingDockTests {
    private let visible = CGRect(x: 0, y: 50, width: 1000, height: 700)
    private let size = CGSize(width: 200, height: 70)

    @Test func defaultPositionIsBottomCenter() {
        let frame = FloatingPlacement.frame(size: size, anchor: nil, visible: visible)
        #expect(frame == CGRect(x: 400, y: 58, width: 200, height: 70))
    }

    @Test func anchorRoundTrip() {
        let frame = CGRect(x: 100, y: 300, width: 200, height: 70)
        let anchor = FloatingPlacement.anchor(for: frame, visible: visible)
        #expect(FloatingPlacement.frame(size: size, anchor: anchor, visible: visible) == frame)
    }

    @Test(arguments: [
        DockAnchor(x: 0, y: 0), DockAnchor(x: 1, y: 1), DockAnchor(x: -4, y: 9),
    ])
    func dockNeverLeavesVisibleArea(anchor: DockAnchor) {
        for area in [visible, CGRect(x: -800, y: -600, width: 800, height: 600)] {
            let frame = FloatingPlacement.frame(size: size, anchor: anchor, visible: area)
            #expect(area.contains(frame))
        }
    }

    @Test func positionAdaptsToSmallerScreen() {
        let anchor = FloatingPlacement.anchor(
            for: CGRect(x: 2300, y: 1300, width: 200, height: 70),
            visible: CGRect(x: 0, y: 0, width: 2560, height: 1400)
        )
        #expect(visible.contains(
            FloatingPlacement.frame(size: size, anchor: anchor, visible: visible)
        ))
    }

    @Test func picksScreenWithMostOverlapOrNearest() {
        let screens = [
            CGRect(x: 0, y: 0, width: 1000, height: 800),
            CGRect(x: 1000, y: 0, width: 1000, height: 800),
        ]
        func index(_ x: CGFloat) -> Int? {
            FloatingPlacement.screenIndex(
                for: CGRect(x: x, y: 10, width: 200, height: 70), screens: screens
            )
        }
        #expect(index(850) == 0)
        #expect(index(950) == 1)
        #expect(index(5000) == 1)
        #expect(index(-5000) == 0)
        #expect(FloatingPlacement.screenIndex(for: .zero, screens: []) == nil)
    }

    @Test func floatingDockStaysUntilHotKey() {
        let input = DockVisibility.Input(isPersistent: true)
        var dock = DockVisibility()
        dock.update(input, now: 0)
        #expect(dock.isVisible)
        #expect(dock.nextDeadline == nil)
        dock.toggle(input)
        dock.update(input, now: 10)
        #expect(!dock.isVisible)
        dock.toggle(input)
        #expect(dock.isVisible)
    }

    @Test func fullScreenHidesFloatingDockOnlyTemporarily() {
        var dock = DockVisibility()
        dock.update(.init(isPersistent: true), now: 0)
        dock.update(.init(isBlocked: true, isPersistent: true), now: 1)
        #expect(!dock.isVisible)
        dock.update(.init(isPersistent: true), now: 2)
        #expect(dock.isVisible)
    }

    @Test func revealOverridesHiding() {
        let input = DockVisibility.Input(isPersistent: true)
        var dock = DockVisibility()
        dock.update(input, now: 0)
        dock.toggle(input)
        dock.reveal(input)
        dock.update(input, now: 1)
        #expect(dock.isVisible)
    }

    @Test func floatingSettingsSurviveSaving() throws {
        let settings = DockBarSettings(
            mode: .floating,
            floatingPositions: ["A": DockAnchor(x: 0.2, y: 0.8)],
            floatingScreen: "A"
        )
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(DockBarSettings.self, from: data) == settings)
    }

    @Test func topDefaultsBelowTheUpperEdge() {
        let frame = FloatingPlacement.frame(size: size, anchor: nil, visible: visible, position: .top)
        #expect(frame == CGRect(x: 400, y: 672, width: 200, height: 70))
    }
}
