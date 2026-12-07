import Foundation
import Testing
@testable import DockyCore

@Suite struct BarManagementTests {
    private func app(_ name: String) -> DockItem {
        DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
    }

    @Test func addBarCreatesEmptyBarWithoutHotKey() {
        var document = DockyDocument(bars: [DockBar(), DockBar()])
        let first = document.bars[0].id
        let id = document.addBar(after: first)
        #expect(document.bars.count == 3)
        #expect(document.bars[1].id == id)
        #expect(document.bars[1].items.isEmpty)
        #expect(document.bars[1].settings.hotKeyEnabled == false)
        let last = document.addBar(after: nil)
        #expect(document.bars.last?.id == last)
    }

    @Test func duplicateGetsNewIDsAndNoHotKey() throws {
        let folder = DockItem(kind: .appFolder(name: "F", apps: [app("a")]))
        var document = DockyDocument(bars: [DockBar(name: "Eins", items: [app("b"), folder])])
        let original = document.bars[0]
        let duplicated = document.duplicateBar(original.id, name: "Kopie")
        let id = try #require(duplicated)
        #expect(document.bars.map(\.id) == [original.id, id])
        let copy = document.bars[1]
        #expect(copy.name == "Kopie")
        #expect(copy.settings.hotKeyEnabled == false)
        #expect(copy.settings.enabled)
        #expect(Set(copy.items.map(\.id)).isDisjoint(with: original.items.map(\.id)))
        guard case let .appFolder(_, copied) = copy.items[1].kind,
              case let .appFolder(_, source) = original.items[1].kind else { Issue.record("kein Ordner"); return }
        #expect(copied[0].id != source[0].id)
        #expect(copied[0].kind == source[0].kind)
        let none = document.duplicateBar(UUID(), name: "x")
        #expect(none == nil)
    }

    @Test func lastBarStays() {
        var document = DockyDocument(bars: [DockBar(), DockBar()])
        let ids = document.bars.map(\.id)
        let removed = document.removeBar(ids[0])
        #expect(removed)
        #expect(document.bars.map(\.id) == [ids[1]])
        let removedLast = document.removeBar(ids[1])
        #expect(!removedLast)
        #expect(document.bars.count == 1)
    }

    @Test func newBarFollowsTemplate() {
        let template = DockBarSettings(position: .left, bottomMargin: 20, mode: .floating)
        let anchor = DockAnchor(x: 0.3, y: 0.7)
        let settings = DockBarSettings.newBar(like: template, screen: "S1", anchor: anchor)
        #expect(settings.position == .left)
        #expect(settings.mode == .floating)
        #expect(settings.bottomMargin == 20)
        #expect(settings.screen == "S1")
        #expect(settings.floatingPositions["S1"] == anchor)
        #expect(settings.hotKeyEnabled == false)
        let edge = DockBarSettings.newBar(like: DockBarSettings(), screen: "S2", anchor: anchor)
        #expect(edge.mode == .edge)
        #expect(edge.floatingPositions.isEmpty)
    }
}
