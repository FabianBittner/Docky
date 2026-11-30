import CoreGraphics
import Testing
@testable import DockyCore

struct VerticalDockTests {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)

    @Test func entriesStackFromTheTopAsWideAsTheWidest() {
        let layout = DockLayout(widthFactors: [1, nil, 3], iconSize: 50, maxLength: 700, autoFit: false, isVertical: true)
        #expect(layout.frames.map(\.minY) == [10, 68, 88])
        #expect(layout.frames.map(\.height) == [50, 12, 50])
        #expect(layout.frames.allSatisfy { $0.minX == 10 && $0.width == 150 })
        #expect(layout.size == CGSize(width: 170, height: 148))
        #expect(layout.index(at: 100) == 2)
        #expect(layout.insertionIndex(at: 40) == 1)
        #expect(layout.along(layout.frames[2]) == CGRect(x: 88, y: 10, width: 50, height: 150))
    }

    @Test func widthDoesNotShrinkIconsVertically() {
        let layout = DockLayout(widthFactors: [3, 3], iconSize: 50, maxLength: 130, autoFit: true, isVertical: true)
        #expect(layout.iconSize == 50)
    }

    @Test func longVerticalDockShrinksThenScrolls() {
        let fitted = DockLayout(isSeparator: Array(repeating: false, count: 10), iconSize: 64, maxLength: 500, autoFit: true, isVertical: true)
        #expect(fitted.iconSize < 64 && fitted.size.height <= 500)
        let scrolled = DockLayout(isSeparator: Array(repeating: false, count: 40), iconSize: 64, maxLength: 500, autoFit: true, isVertical: true)
        #expect(scrolled.size.height == 500 && scrolled.maxScrollOffset == scrolled.contentLength - 500)
    }

    @Test func labelsWidenAndLengthen() {
        let layout = DockLayout(isSeparator: [false], iconSize: 50, maxLength: 500, autoFit: false, showLabels: true, isVertical: true)
        #expect(layout.frames[0].size == CGSize(width: 70, height: 66))
    }

    @Test func sitsAtTheChosenSide() {
        let size = CGSize(width: 70, height: 300)
        let left = DockGeometry.panelFrame(size: size, screen: screen, bottomMargin: 8, position: .left)
        let right = DockGeometry.panelFrame(size: size, screen: screen, bottomMargin: 8, position: .right)
        #expect(left.origin == CGPoint(x: 8, y: 250))
        #expect(right.origin == CGPoint(x: 922, y: 250))
        #expect(FloatingPlacement.frame(size: size, anchor: nil, visible: screen, position: .right) == right)
    }

    @Test func revealsAtItsEdgeOnly() {
        #expect(DockGeometry.isAtEdge(CGPoint(x: 999, y: 400), screen: screen, position: .right))
        #expect(!DockGeometry.isAtEdge(CGPoint(x: 999, y: 400), screen: screen, position: .left))
        #expect(DockGeometry.isAtEdge(CGPoint(x: 0, y: 400), screen: screen, position: .left))
        #expect(!DockGeometry.isAtEdge(CGPoint(x: 400, y: 0), screen: screen, position: .left))
        let panel = CGRect(x: 922, y: 250, width: 70, height: 300)
        #expect(DockGeometry.isInKeepArea(CGPoint(x: 998, y: 300), panel: panel, screen: screen, position: .right))
        #expect(!DockGeometry.isInKeepArea(CGPoint(x: 800, y: 300), panel: panel, screen: screen, position: .right))
    }

    @Test func popupsOpenTowardsTheMiddle() {
        let size = CGSize(width: 200, height: 100)
        let atLeft = CGRect(x: 8, y: 300, width: 70, height: 50)
        let atRight = CGRect(x: 922, y: 300, width: 70, height: 50)
        #expect(DockGeometry.popupFrame(size: size, anchor: atLeft, visible: screen, dock: .left).minX == 88)
        #expect(DockGeometry.popupFrame(size: size, anchor: atRight, visible: screen, dock: .right).maxX == 912)
        // Schwebend am falschen Rand: auf die andere Seite.
        #expect(DockGeometry.popupFrame(size: size, anchor: atLeft, visible: screen, dock: .right).minX == 88)
    }

    @Test func appleDockOnTheSameSideKeepsItsSpace() {
        let info = AppleDockInfo(edge: .right, isAutoHidden: false)
        let visible = CGRect(x: 0, y: 0, width: 930, height: 770)
        #expect(info.reserved(at: .right, screen: screen, visible: visible, isSuppressed: false) == 70)
        #expect(info.reserved(at: .left, screen: screen, visible: visible, isSuppressed: false) == 0)
    }

    @Test func onlySidesStandVertically() {
        #expect(DockPosition.allCases.filter { !$0.isHorizontal } == [.left, .right])
        let size = CGSize(width: 300, height: 70)
        let visible = CGRect(x: 0, y: 0, width: 1000, height: 775)
        let top = DockGeometry.panelFrame(size: size, screen: screen, bottomMargin: 8, position: .top, visible: visible)
        #expect(top == CGRect(x: 350, y: 697, width: 300, height: 70))
    }
}
