import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

struct SlimBarTests {
    private func layout(_ count: Int = 6, thickness: CGFloat = 30, maxLength: CGFloat = 900, separators: Set<Int> = []) -> DockLayout {
        let metrics = SlimBar.metrics(thickness: thickness)
        return DockLayout(
            widthFactors: (0..<count).map { separators.contains($0) ? nil : 1 },
            iconSize: thickness - 2 * metrics.inset, maxLength: maxLength, autoFit: true,
            isVertical: true, metrics: metrics
        )
    }

    @Test func restingStripIsAsThickAsConfigured() {
        for thickness in stride(from: SlimBar.thicknessRange.lowerBound, through: SlimBar.thicknessRange.upperBound, by: 1) {
            let expected = CGFloat(thickness)
            #expect(layout(thickness: expected).size.width == expected)
        }
    }

    @Test func tileLayoutKeepsItsMetrics() {
        let tiles = DockLayout(widthFactors: [1, nil, 1], iconSize: 50, maxLength: 1000, autoFit: false)
        #expect(tiles.frames[0].origin == CGPoint(x: 10, y: 10))
        let expected: CGFloat = 148 // 10 + 50 + 8 + 12 + 8 + 50 + 10
        #expect(tiles.contentLength == expected)
    }

    @Test func closedExpansionIsTheStrip() {
        let layout = layout()
        let closed = SlimExpansion(layout: layout, index: nil, length: 0)
        #expect(closed.strip == 0...layout.size.height)
        #expect(closed.card == nil)
        #expect(closed.shift(of: 3) == 0)
        // Ein Eintrag, den es nicht mehr gibt, öffnet nichts.
        #expect(SlimExpansion(layout: layout, index: 99, length: 90).index == nil)
    }

    @Test func cardCoversRestingPlaceAndNeighboursMakeRoom() throws {
        let layout = layout()
        for index in 0..<6 {
            for room in [CGFloat.infinity, 20, 0] {
                let open = SlimExpansion(layout: layout, index: index, length: 96, room: (room, room))
                let card = try #require(open.card)
                let cell = layout.along(layout.frames[index])
                #expect(card.lowerBound <= cell.minX && card.upperBound >= cell.maxX)
                #expect(card.lowerBound >= -room && card.upperBound <= layout.size.height + room)
                #expect(open.strip.lowerBound <= card.lowerBound && open.strip.upperBound >= card.upperBound)
                for other in 0..<6 where other != index {
                    let frame = layout.along(layout.frames[other]).offsetBy(dx: open.shift(of: other), dy: 0)
                    #expect(frame.maxX <= card.lowerBound || frame.minX >= card.upperBound)
                }
            }
        }
    }

    @Test func pointerStaysOnTheOpenCardWhileSweepingTheStrip() throws {
        let layout = layout()
        var open = SlimExpansion(layout: layout, index: nil, length: 0)
        var visited: [Int] = []
        for along in stride(from: CGFloat(1), to: layout.size.height, by: 1) {
            let index = try #require(SlimHover.target(
                along: along, across: 10, layout: layout, expansion: open, depth: 120
            ) { _ in true })
            open = SlimExpansion(layout: layout, index: index, length: 96)
            #expect(open.card?.contains(along) == true)
            if visited.last != index { visited.append(index) }
        }
        // Jeder Eintrag öffnet sich genau einmal, ohne Flackern.
        #expect(visited == Array(0..<6))
    }

    @Test func cardHoldsThePointerBeyondTheStrip() {
        let layout = layout()
        let open = SlimExpansion(layout: layout, index: 2, length: 96)
        func target(_ along: CGFloat, _ across: CGFloat) -> Int? {
            SlimHover.target(along: along, across: across, layout: layout, expansion: open, depth: 120) { _ in true }
        }
        let card = open.card!
        // Auf der Karte zählt nicht, welcher Nachbar dort ruhen würde.
        #expect(target(card.lowerBound + 2, 80) == 2)
        #expect(target(card.upperBound - 2, 80) == 2)
        #expect(target(card.upperBound + 10, 80) == nil)
        #expect(target(card.lowerBound + 2, 140) == nil)
    }

    @Test func nothingOpensBesideTheStrip() {
        let layout = layout()
        let closed = SlimExpansion(layout: layout, index: nil, length: 0)
        #expect(SlimHover.target(along: -5, across: 10, layout: layout, expansion: closed, depth: 30) { _ in true } == nil)
        #expect(SlimHover.target(along: 40, across: 35, layout: layout, expansion: closed, depth: 30) { _ in true } == nil)
    }

    @Test func separatorsKeepTheNeighbourOpen() {
        let layout = layout(3, separators: [1])
        let middle = layout.along(layout.frames[1]).midX
        let closed = SlimExpansion(layout: layout, index: nil, length: 0)
        let open = SlimExpansion(layout: layout, index: 0, length: 60)
        let canExpand: (Int) -> Bool = { $0 != 1 }
        #expect(SlimHover.target(along: middle, across: 5, layout: layout, expansion: closed, depth: 30, canExpand: canExpand) == nil)
        #expect(SlimHover.target(along: middle, across: 5, layout: layout, expansion: open, depth: 90, canExpand: canExpand) == 0)
    }

    @Test func emptyBarOpensNothing() {
        let layout = layout(0)
        let closed = SlimExpansion(layout: layout, index: nil, length: 0)
        #expect(SlimHover.target(along: 5, across: 5, layout: layout, expansion: closed, depth: 30) { _ in true } == nil)
    }

    @Test func scrolledBarOpensTheVisibleEntry() {
        let layout = layout(60, maxLength: 400)
        let offset = layout.maxScrollOffset
        #expect(offset > 0)
        let closed = SlimExpansion(layout: layout, index: nil, length: 0)
        let index = SlimHover.target(
            along: 395, across: 5, layout: layout, expansion: closed, depth: 30, scrollOffset: offset
        ) { _ in true }
        #expect(index == 59)
    }

    @Test func outlineFillsStripAndCard() {
        let size = CGSize(width: 150, height: 400)
        let outline = SlimOutline(start: 50, end: 350, cardStart: 150, cardEnd: 240, depth: 140, thickness: 30)
        let left = outline.path(position: .left, in: size)
        #expect(left.boundingBoxOfPath == CGRect(x: 0, y: 50, width: 140, height: 300))
        #expect(left.contains(CGPoint(x: 120, y: 195)))
        #expect(!left.contains(CGPoint(x: 60, y: 100)))
        let right = outline.path(position: .right, in: size)
        #expect(right.boundingBoxOfPath == CGRect(x: 10, y: 50, width: 140, height: 300))
        #expect(right.contains(CGPoint(x: 145, y: 60)))
    }

    /// Neben der ersten Karte bliebe sonst ein winziger Absatz stehen.
    @Test func cardAtTheEndAbsorbsTheStrip() {
        let outline = SlimOutline(start: 42, end: 350, cardStart: 50, cardEnd: 140, depth: 140, thickness: 30)
        let box = outline.path(position: .left, in: CGSize(width: 160, height: 400)).boundingBoxOfPath
        #expect(box.minY == CGFloat(50))
        #expect(box.maxY == CGFloat(350))
    }

    @Test func outlineStaysInBoundsWhileAnimating() {
        // Eine Feder schießt über; auch dann darf die Form nicht ausbrechen.
        for depth in stride(from: CGFloat(20), through: 150, by: 5) {
            for cardStart in stride(from: CGFloat(30), through: 320, by: 10) {
                let outline = SlimOutline(
                    start: 50, end: 350, cardStart: cardStart, cardEnd: cardStart + 90, depth: depth, thickness: 30
                )
                let box = outline.path(position: .left, in: CGSize(width: 160, height: 400)).boundingBoxOfPath
                #expect(box.minX >= 0 && box.maxX <= max(depth, 30) + 0.01)
                #expect(box.minY >= 49.99 && box.maxY <= 350.01)
            }
        }
    }

    @Test func settingsSurviveCodingAndOldFilesStayTiled() throws {
        var settings = DockBarSettings(position: .right, style: .slim, slimThickness: 24)
        let copy = try JSONDecoder().decode(DockBarSettings.self, from: JSONEncoder().encode(settings))
        #expect(copy == settings)
        #expect(copy.isSlim && copy.edgeMargin == 0)
        settings.mode = .floating
        #expect(!settings.isSlim && settings.edgeMargin == settings.bottomMargin)
        let old = try JSONDecoder().decode(DockBarSettings.self, from: Data("{}".utf8))
        #expect(old.style == .tiles && old.slimThickness == SlimBar.defaultThickness)
        #expect(DockBarSettings(slimThickness: 500).slimThickness == SlimBar.thicknessRange.upperBound)
    }

    @Test func cardShowsWidgetsInDetail() {
        let entry = DockEntry(.item(DockItem(kind: .widget(.battery(BatteryOptions(style: .small))))))
        #expect(entry.detailed.id == entry.id)
        #expect(entry.detailed.widget == .battery(BatteryOptions(style: .wide)))
        // Termine brauchen eine Berechtigung, die nicht nebenbei nötig werden darf.
        #expect(DockWidget.calendar(CalendarOptions(style: .date)).detailed == .calendar(CalendarOptions(style: .month)))
    }
}
