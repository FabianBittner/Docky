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

    @Test func windowCardAddsUpItsPreviewsAndKeepsRoomForANote() {
        let pad = 2 * SlimBar.cardPadding
        let two = SlimBar.card(.windows(widths: [100, 190]), tile: 48, isVertical: false)
        #expect(two.along == 100 + 190 + SlimBar.windowGap + pad)
        #expect(two.across == SlimBar.windowHeight + pad)
        let none = SlimBar.card(.windows(widths: []), tile: 48, isVertical: false)
        #expect(none.along == SlimBar.windowNote + pad)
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
        // Ein Eintrag, den es nicht mehr gibt, öffnet nichts.
        #expect(SlimExpansion(layout: layout, index: 99, length: 90).index == nil)
    }

    @Test func cardCoversItsEntryAndTheStripNeverGrows() throws {
        let layout = layout()
        for index in 0..<6 {
            for room in [CGFloat.infinity, 20, 0] {
                let open = SlimExpansion(layout: layout, index: index, length: 96, room: (room, room))
                let card = try #require(open.card)
                let cell = layout.along(layout.frames[index])
                #expect(card.lowerBound <= cell.minX && card.upperBound >= cell.maxX)
                #expect(card.lowerBound >= -room && card.upperBound <= layout.size.height + room)
                #expect(open.strip == 0...layout.size.height)
            }
        }
    }

    /// Unten ist die Karte breiter als ihr Eintrag; im Streifen zählt trotzdem der Eintrag unter dem
    /// Zeiger, nicht die Karte, und über dem Spalt hält die Karte.
    @Test func wideCardDoesNotSwallowItsNeighbours() {
        let layout = DockLayout(
            widthFactors: [1, 1, 1, 1], iconSize: 30 - 2 * SlimBar.metrics(thickness: 30).inset, maxLength: 900,
            autoFit: true, isVertical: false, metrics: SlimBar.metrics(thickness: 30)
        )
        let open = SlimExpansion(layout: layout, index: 1, length: 240)
        let next = layout.along(layout.frames[2]).midX
        #expect(open.card!.contains(next))
        func target(_ across: CGFloat) -> Int? {
            SlimHover.target(along: next, across: across, layout: layout, expansion: open, depth: 200) { _ in true }
        }
        #expect(target(10) == 2)
        #expect(target(33) == 1)
        #expect(target(150) == 1)
        #expect(target(210) == nil)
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

    @Test func outlineIsStripAndCardAboveIt() {
        let size = CGSize(width: 180, height: 400)
        let outline = SlimOutline(start: 50, end: 350, cardStart: 120, cardEnd: 260, depth: 170, thickness: 30)
        let left = outline.path(position: .left, in: size)
        // Am Rand läuft die Form um die konkave Rundung (12 bei Dicke 30) nach außen aus.
        let flare = outline.flare
        #expect(left.boundingBoxOfPath == CGRect(x: 0, y: 50 - flare, width: 170, height: 300 + 2 * flare))
        // Streifen und Zunge sind ein Körper, ohne Spalt.
        #expect(left.contains(CGPoint(x: 15, y: 60)))
        #expect(left.contains(CGPoint(x: 33, y: 190)))
        #expect(!left.contains(CGPoint(x: 33, y: 80)))
        #expect(left.contains(CGPoint(x: 100, y: 190)))
        #expect(!left.contains(CGPoint(x: 100, y: 100)))
        let right = outline.path(position: .right, in: size)
        #expect(right.boundingBoxOfPath == CGRect(x: 10, y: 50 - flare, width: 170, height: 300 + 2 * flare))
        #expect(right.contains(CGPoint(x: 175, y: 60)))
        let bottom = outline.path(position: .bottom, in: CGSize(width: 400, height: 180))
        #expect(bottom.contains(CGPoint(x: 190, y: 80)))
        #expect(bottom.contains(CGPoint(x: 190, y: 147)))
    }

    @Test func appGridWrapsAfterFiveColumns() {
        #expect(SlimBar.appGrid(count: 0) == (1, 1))
        #expect(SlimBar.appGrid(count: 3) == (3, 1))
        #expect(SlimBar.appGrid(count: 6) == (5, 2))
        #expect(SlimBar.appGrid(count: 99) == (5, 4))
        let card = SlimBar.card(.apps(columns: 5, rows: 2), tile: 50, isVertical: false)
        #expect(card.along == 5 * SlimBar.appCell.width + 4 * SlimBar.appCellGap + 2 * SlimBar.cardPadding)
    }

    @Test func closedOutlineIsOnlyTheStrip() {
        let outline = SlimOutline(start: 0, end: 300, cardStart: 100, cardEnd: 200, depth: 30, thickness: 30)
        let box = outline.path(position: .bottom, in: CGSize(width: 300, height: 200)).boundingBoxOfPath
        #expect(box == CGRect(x: -outline.flare, y: 170, width: 300 + 2 * outline.flare, height: 30))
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
                let flare = outline.flare
                #expect(box.minY >= min(cardStart, 50) - flare - 0.01 && box.maxY <= max(cardStart + 90, 350) + flare + 0.01)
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
