import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

@Suite struct BarArrangementTests {
    private typealias Item = BarArrangement.Item

    private let screen = BarArrangement.Screen(
        frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
        visible: CGRect(x: 0, y: 0, width: 1600, height: 975)
    )

    private func item(
        _ number: UInt8, _ position: DockPosition = .bottom, _ alignment: BarAlignment = .center,
        mode: DockMode = .edge, length: CGFloat = 400, min: CGFloat = 100, thickness: CGFloat = 70,
        anchor: DockAnchor? = nil
    ) -> Item {
        Item(
            id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, number)),
            mode: mode, position: position, alignment: alignment, length: length, minLength: min,
            thickness: thickness, anchor: anchor
        )
    }

    private func frames(_ items: [Item], on screen: BarArrangement.Screen? = nil) -> [CGRect] {
        let result = BarArrangement.arrange(items, on: screen ?? self.screen)
        return items.compactMap { result[$0.id]?.frame }
    }

    private func overlap(_ frames: [CGRect]) -> Bool {
        frames.indices.contains { first in
            frames.indices.contains { second in
                guard first < second else { return false }
                let shared = frames[first].intersection(frames[second])
                return !shared.isNull && shared.width > 0 && shared.height > 0
            }
        }
    }

    /// Eine einzelne Leiste steht genau da, wo sie vorher stand.
    @Test(arguments: [DockPosition.bottom, .left, .right], [CGFloat(300), 901, 1600])
    func singleEdgeBarKeepsItsFrame(position: DockPosition, length: CGFloat) {
        // Mit Apple-Dock links, der sichtbare Bereich ist dort schmaler.
        let screen = BarArrangement.Screen(
            frame: CGRect(x: -1600, y: 100, width: 1600, height: 1000),
            visible: CGRect(x: -1530, y: 100, width: 1530, height: 975)
        )
        let bar = Item(id: UUID(), position: position, length: length, thickness: 71, margin: 13, reserved: 20)
        let size = position.isHorizontal
            ? CGSize(width: length, height: 71) : CGSize(width: 71, height: length)
        var expected = DockGeometry.panelFrame(
            size: size, screen: screen.frame, bottomMargin: 33, position: position, visible: screen.visible
        )
        // Seitlich bleibt die Menüleiste frei; waagerecht zählt die Bildschirmmitte.
        let visible = screen.visible
        if !position.isHorizontal {
            expected.origin.y = max(min(expected.minY, visible.maxY - expected.height), visible.minY)
        }
        let placement = BarArrangement.arrange([bar], on: screen)[bar.id]
        #expect(placement?.frame == expected)
        // Länger als der Bildschirm ist nur der Fall seitlich mit 1600 Punkt.
        if length <= (position.isHorizontal ? screen.frame.width : screen.frame.height) {
            #expect(placement.map { screen.frame.contains($0.frame) } == true)
        }
        #expect(placement?.maxLength == length)
        #expect(placement?.fit(size) == expected)
    }

    @Test(arguments: DockPosition.allCases, [DockAnchor?.none, DockAnchor(x: 0.8, y: 0.6)])
    func singleFloatingBarKeepsItsFrame(position: DockPosition, anchor: DockAnchor?) {
        let bar = item(1, position, mode: .floating, anchor: anchor)
        let size = position.isHorizontal ? CGSize(width: 400, height: 70) : CGSize(width: 70, height: 400)
        let expected = FloatingPlacement.frame(
            size: size, anchor: anchor, visible: screen.visible, position: position
        )
        #expect(frames([bar]) == [expected])
    }

    @Test func alignmentsSitAtStartMiddleAndEnd() {
        let horizontal = frames([item(1, .bottom, .end), item(2, .bottom, .start), item(3)])
        #expect(horizontal.map(\.minX) == [1192, 8, 600])
        #expect(horizontal.map(\.minY) == [8, 86, 164])
        // Anfang ist senkrecht oben.
        let vertical = frames([
            item(1, .left, .start, length: 200), item(2, .left, .center, length: 200),
            item(3, .left, .end, length: 200),
        ])
        #expect(vertical.map(\.maxY) == [967, 588, 208])
        #expect(vertical.map(\.minX) == [8, 86, 164])
    }

    /// Am selben Rand übereinander (oben, unten) oder nebeneinander (links, rechts), die erste
    /// Leiste der Einstellungen am Rand.
    @Test(arguments: DockPosition.allCases, BarAlignment.allCases)
    func sameEdgeStacksInDocumentOrder(position: DockPosition, alignment: BarAlignment) {
        let items = (1...3).map { item(UInt8($0), position, alignment, length: 200) }
        let result = frames(items)
        #expect(!overlap(result))
        switch position {
        case .bottom: #expect(result[0].minY == 8 && result[1].minY == result[0].maxY + 8 && result[2].minY == result[1].maxY + 8)
        case .top: #expect(result[1].maxY == result[0].minY - 8 && result[2].maxY == result[1].minY - 8)
        case .left: #expect(result[0].minX == 8 && result[1].minX == result[0].maxX + 8 && result[2].minX == result[1].maxX + 8)
        case .right: #expect(result[1].maxX == result[0].minX - 8 && result[2].maxX == result[1].minX - 8)
        }
        let along = position.isHorizontal ? result.map(\.minX) : result.map(\.minY)
        #expect(Set(along).count == 1)
    }

    @Test func stackedBarsKeepTheirLength() {
        let items = [item(1, length: 1400), item(2, length: 300), item(3, length: 1400)]
        let result = BarArrangement.arrange(items, on: screen)
        #expect(items.map { result[$0.id]!.maxLength } == [1400, 300, 1400])
        #expect(!overlap(frames(items)))
    }

    @Test func appleDockModeStacksWithEdgeBars() {
        let items = [item(1), item(2, mode: .appleDock)]
        let result = BarArrangement.arrange(items, on: screen)
        #expect(result[items[1].id]?.frame.minY == result[items[0].id]!.frame.maxY + 8)
        #expect(result[items[1].id]?.mode == .appleDock)
        let size = CGSize(width: 300, height: 50)
        #expect(result[items[1].id]?.fit(size).minY == result[items[1].id]?.frame.minY)
    }

    @Test func edgeGroupHoldsBarsOfTheSameEdge() {
        let items = [item(1), item(2, .left), item(3, mode: .appleDock), item(4, mode: .floating)]
        let result = BarArrangement.arrange(items, on: screen)
        let ids = items.map(\.id)
        #expect(Set(BarArrangement.edgeGroup(of: ids[0], in: result)) == [ids[0], ids[2]])
        #expect(BarArrangement.edgeGroup(of: ids[1], in: result) == [ids[1]])
        #expect(BarArrangement.edgeGroup(of: ids[3], in: result) == [ids[3]])
        #expect(BarArrangement.edgeGroup(of: UUID(), in: result).isEmpty)
    }

    @Test(arguments: DockPosition.allCases)
    func furtherRowsGoInwards(position: DockPosition) {
        let items = (1...3).map { item(UInt8($0), position, length: 900, min: 700) }
        let result = frames(items)
        #expect(!overlap(result))
        #expect(result.allSatisfy { screen.frame.contains($0) })
        switch position {
        case .bottom: #expect(result[1].minY == result[0].maxY + 8)
        case .top: #expect(result[1].maxY == result[0].minY - 8)
        case .left: #expect(result[1].minX == result[0].maxX + 8)
        case .right: #expect(result[1].maxX == result[0].minX - 8)
        }
    }

    @Test func cornersStayFree() {
        let items = [
            item(1, .bottom, length: 1600), item(2, .left, length: 975), item(3, .right, length: 975),
            item(4, .top, length: 1600),
        ]
        let result = frames(items)
        #expect(!overlap(result))
        #expect(result.allSatisfy { screen.frame.contains($0) })
        // Die frühere Leiste behält ihre Länge.
        #expect(result[0].width == 1600)
        #expect(result[1].minY >= result[0].maxY + 8)
    }

    @Test func earlierEdgeHasPriority() {
        let side = frames([item(1, .left, length: 975), item(2, .bottom, length: 1600)])
        #expect(side[0].height == 975)
        #expect(side[1].minX == side[0].maxX + 8)
        #expect(!overlap(side))
    }

    @Test func barsThatDoNotMeetAreNotShortened() {
        let items = [item(1, .bottom), item(2, .left), item(3, .right), item(4, .top)]
        let result = BarArrangement.arrange(items, on: screen)
        for item in items { #expect(result[item.id]?.maxLength == 400) }
    }

    @Test func floatingBarsAvoidEdgeBarsAndEachOther() {
        let low = DockAnchor(x: 0.5, y: 0)
        let items = [
            item(1, .bottom, length: 800), item(2, mode: .floating, anchor: low),
            item(3, mode: .floating, anchor: low), item(4, mode: .floating, anchor: low),
        ]
        let before = items
        let result = frames(items)
        #expect(!overlap(result))
        #expect(result.allSatisfy { screen.visible.contains($0) })
        #expect(result[1].minY == result[0].maxY + 8)
        #expect(items == before)
    }

    @Test func floatingWithoutRoomStaysInside() {
        let items = (1...3).map { item(UInt8($0), mode: .floating, length: 975, thickness: 900) }
        let result = frames(items)
        #expect(result.allSatisfy { screen.visible.contains($0) })
        #expect(result == frames(items))
    }

    @Test(arguments: DockPosition.allCases)
    func withoutRoomTheResultIsStableAndOnScreen(position: DockPosition) {
        let small = BarArrangement.Screen(
            frame: CGRect(x: 0, y: 0, width: 300, height: 220),
            visible: CGRect(x: 0, y: 0, width: 300, height: 195)
        )
        let items = (1...6).map { item(UInt8($0), position, length: 500, min: 250) }
        let result = frames(items, on: small)
        #expect(result.count == 6)
        #expect(result == frames(items, on: small))
        for frame in result {
            if position.isHorizontal {
                #expect(frame.minY >= 0 && frame.maxY <= 195)
                #expect(frame.minX >= 0 && frame.maxX <= 300)
            } else {
                #expect(frame.minX >= 0 && frame.maxX <= 300)
                #expect(frame.minY >= 0 && frame.maxY <= 195)
            }
        }
    }

    /// Sichtbarkeit ist keine Eingabe: Dieselbe Eingabe ergibt dieselbe Anordnung.
    @Test func sameInputGivesSameArrangement() {
        let items = [
            item(1, length: 900), item(2, .bottom, .start, length: 900), item(3, .left),
            item(4, mode: .floating),
        ]
        let first = BarArrangement.arrange(items, on: screen)
        for _ in 0..<5 {
            #expect(BarArrangement.arrange(items, on: screen) == first)
        }
    }

    @Test func smallerWindowStaysAtItsEdge() {
        let slot = CGRect(x: 100, y: 8, width: 400, height: 70)
        let size = CGSize(width: 300, height: 50)
        func fit(_ position: DockPosition, _ alignment: BarAlignment) -> CGRect {
            BarArrangement.Placement(frame: slot, maxLength: 400, position: position, alignment: alignment).fit(size)
        }
        #expect(fit(.bottom, .start).origin == CGPoint(x: 100, y: 8))
        #expect(fit(.bottom, .end).origin == CGPoint(x: 200, y: 8))
        #expect(fit(.top, .center).origin == CGPoint(x: 150, y: 28))
    }

    @Test func topBarSitsBelowMenuBarAndCutout() {
        let frame = CGRect(x: 0, y: 0, width: 1500, height: 970)
        for (visibleHeight, notch, menu, top) in [
            (CGFloat(933), CGFloat(32), CGFloat(24), CGFloat(933)),
            // Menüleiste automatisch ausgeblendet.
            (970, 32, 24, 938), (970, 0, 24, 946), (945, 0, 24, 945),
        ] {
            let visible = CGRect(x: 0, y: 0, width: 1500, height: visibleHeight)
            let usable = DockGeometry.usableTop(
                screen: frame, visible: visible, notchInset: notch, menuBarHeight: menu
            )
            #expect(usable == top)
            let bars = [item(1, .top), item(2, .top, mode: .floating, anchor: DockAnchor(x: 0.1, y: 1))]
            let result = frames(bars, on: .init(frame: frame, visible: visible, top: usable))
            #expect(result[0].maxY == top - 8)
            #expect(result.allSatisfy { $0.maxY <= top })
        }
    }
}
