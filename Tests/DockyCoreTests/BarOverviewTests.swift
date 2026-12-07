import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

@Suite struct BarOverviewTests {
    @Test func scalesHullAndFlipsY() {
        let left = BarOverview.ScreenInfo(id: "L", name: "L", frame: CGRect(x: 0, y: 0, width: 1000, height: 500))
        let right = BarOverview.ScreenInfo(id: "R", name: "R", frame: CGRect(x: 1000, y: 0, width: 1000, height: 500))
        let id = UUID()
        let bar = BarOverview.BarInfo(id: id, screen: 0, frame: CGRect(x: 0, y: 0, width: 1000, height: 50), isAutomatic: true)
        let preview = BarOverview.preview(.init(screens: [left, right], bars: [bar]), fitting: CGSize(width: 200, height: 100))
        #expect(preview.screens.map(\.frame) == [
            CGRect(x: 0, y: 0, width: 100, height: 50), CGRect(x: 100, y: 0, width: 100, height: 50),
        ].map { $0.offsetBy(dx: 0, dy: 25) })
        #expect(preview.bars.first?.frame == CGRect(x: 0, y: 70, width: 100, height: 5))
        #expect(preview.bars.first?.isAutomatic == true)
    }

    @Test func emptyAndInvalidInput() {
        let size = CGSize(width: 10, height: 10)
        #expect(BarOverview.preview(.init(screens: [], bars: []), fitting: size).screens.isEmpty)
        let screen = BarOverview.ScreenInfo(id: "S", name: "S", frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let stray = BarOverview.BarInfo(id: UUID(), screen: 3, frame: .zero, isAutomatic: false)
        #expect(BarOverview.preview(.init(screens: [screen], bars: [stray]), fitting: size).bars.isEmpty)
    }
}
