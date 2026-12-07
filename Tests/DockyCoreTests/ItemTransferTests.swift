import Foundation
import Testing
@testable import DockyCore

@Suite struct ItemTransferTests {
    private func app(_ name: String) -> DockItem {
        DockItem(kind: .app(bundleID: "com.example.\(name)", path: "/Applications/\(name).app"))
    }

    private func document(_ a: [DockItem], _ b: [DockItem]) -> DockyDocument {
        DockyDocument(bars: [DockBar(items: a), DockBar(items: b)])
    }

    @Test func movesItemKeepingID() {
        let item = app("a")
        var doc = document([item, app("x")], [app("y")])
        let source = doc.bars[0].id, target = doc.bars[1].id
        let result = doc.transferItem(item.id, from: source, to: target, at: 0, copy: false)
        #expect(result == item.id)
        #expect(doc.bars[0].items.count == 1)
        #expect(doc.bars[1].items.first?.id == item.id)
    }

    @Test func copyKeepsOriginalWithNewIDs() throws {
        let folder = DockItem(kind: .appFolder(name: "F", apps: [app("a")]))
        var doc = document([folder], [])
        let source = doc.bars[0].id, target = doc.bars[1].id
        let result = doc.transferItem(folder.id, from: source, to: target, at: 0, copy: true)
        let new = try #require(result)
        #expect(new != folder.id)
        #expect(doc.bars[0].items == [folder])
        #expect(doc.bars[1].items.count == 1)
    }

    @Test func idCollisionGetsNewID() throws {
        let item = DockItem(kind: .folder(path: "/tmp"))
        var other = item
        other.kind = .folder(path: "/var")
        var doc = document([item], [other])
        let (from, to) = (doc.bars[0].id, doc.bars[1].id)
        let result = doc.transferItem(item.id, from: from, to: to, at: 5, copy: false)
        let new = try #require(result)
        #expect(new != item.id)
        #expect(doc.bars[1].items.map(\.id) == [other.id, new])
    }

    @Test func duplicateAppIsNotAddedTwice() {
        let item = app("a")
        var existing = app("a")
        existing.id = UUID()
        var doc = document([item], [app("z"), existing])
        _ = doc.transferItem(item.id, from: doc.bars[0].id, to: doc.bars[1].id, at: 0, copy: true)
        #expect(doc.bars[1].items.count == 2)
        #expect(doc.bars[1].items.first?.id == existing.id)
    }

    @Test func existingSystemItemIsRejected() {
        let trash = DockItem(kind: .system(.trash))
        let doc0 = document([trash], [DockItem(kind: .system(.trash))])
        var doc = doc0
        #expect(!doc.canReceive(trash, in: doc.bars[1].id))
        let result = doc.transferItem(trash.id, from: doc.bars[0].id, to: doc.bars[1].id, at: 0, copy: false)
        #expect(result == nil)
        #expect(doc == doc0)
    }

    @Test func sameBarMoves() {
        let a = app("a"), b = app("b"), c = app("c")
        var doc = DockyDocument(bars: [DockBar(items: [a, b, c])])
        let bar = doc.bars[0].id
        let result = doc.transferItem(a.id, from: bar, to: bar, at: 3, copy: true)
        #expect(result == a.id)
        #expect(doc.bars[0].items.map(\.id) == [b.id, c.id, a.id])
    }

    @Test func indexIsClamped() {
        let item = app("a")
        var doc = document([item], [app("y")])
        _ = doc.transferItem(item.id, from: doc.bars[0].id, to: doc.bars[1].id, at: -4, copy: false)
        #expect(doc.bars[1].items.first?.id == item.id)
        var doc2 = document([item], [app("y")])
        _ = doc2.transferItem(item.id, from: doc2.bars[0].id, to: doc2.bars[1].id, at: 99, copy: false)
        #expect(doc2.bars[1].items.last?.id == item.id)
    }
}
