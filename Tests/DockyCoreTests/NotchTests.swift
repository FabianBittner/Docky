import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct NotchTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func cutoutFromSideAreas() throws {
        let left = CGRect(x: 0, y: 950, width: 665, height: 32)
        let right = CGRect(x: 848, y: 950, width: 664, height: 32)
        let cutout = try #require(NotchGeometry.cutout(screen: screen, topInset: 32, leftArea: left, rightArea: right))
        #expect(cutout == CGRect(x: 665, y: 950, width: 183, height: 32))
        #expect(NotchGeometry.cutout(screen: screen, topInset: 0, leftArea: left, rightArea: right) == nil)
        #expect(NotchGeometry.cutout(screen: screen, topInset: 32, leftArea: nil, rightArea: right) == nil)
        #expect(NotchGeometry.collapsed(cutout: cutout, showsWings: true).width == 183 + 2 * NotchGeometry.wing)
        let expanded = NotchGeometry.expanded(cutout: cutout, screen: screen, width: 580, height: 190)
        #expect(expanded.maxY == 982 && expanded.height == 222 && abs(expanded.midX - cutout.midX) < 0.001)
    }

    @Test func opensAfterDelayAndClosesLater() {
        var v = NotchVisibility()
        v.update(.init(overCollapsed: true, overExpanded: true), now: 0)
        #expect(!v.isExpanded && v.deadline == NotchVisibility.openDelay)
        v.update(.init(overCollapsed: true, overExpanded: true), now: 0.2)
        #expect(v.isExpanded)
        v.update(.init(overExpanded: true), now: 1)
        v.update(.init(), now: 2)
        v.update(.init(isHeld: true), now: 3)
        #expect(v.isExpanded && v.deadline == nil)
        v.update(.init(), now: 4)
        v.update(.init(), now: 4.5)
        #expect(!v.isExpanded)
    }

    @Test func clickModeIgnoresHover() {
        var v = NotchVisibility()
        v.update(.init(overCollapsed: true, opensOnHover: false), now: 0)
        v.update(.init(overCollapsed: true, opensOnHover: false), now: 5)
        #expect(!v.isExpanded)
        v.expand()
        #expect(v.isExpanded)
        v.collapse()
        #expect(!v.isExpanded)
    }

    @Test func settingsRoundTripAndSkipBrokenItems() throws {
        let settings = NotchSettings(idle: .weather, width: 9999, items: [DockItem(kind: .folder(path: "/tmp"))])
        #expect(settings.width == 820)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(NotchSettings.self, from: data) == settings)
        let json = #"{"items": ["x", {"id": "00000000-0000-0000-0000-000000000001", "type": "separator"}]}"#
        #expect(try JSONDecoder().decode(NotchSettings.self, from: Data(json.utf8)).items.count == 1)
    }
}
