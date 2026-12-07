import CoreGraphics
import Foundation
import Testing
@testable import DockyCore

@Suite struct DockLayoutTests {
    private func layout(
        _ separators: [Bool], iconSize: CGFloat = 48, maxLength: CGFloat = 1000, autoFit: Bool = false
    ) -> DockLayout {
        DockLayout(isSeparator: separators, iconSize: iconSize, maxLength: maxLength, autoFit: autoFit)
    }

    @Test func placesItemsInARow() {
        let result = layout([false, true, false])
        #expect(result.frames.map(\.minX) == [10, 66, 86])
        #expect(result.frames.map(\.width) == [48, 12, 48])
        #expect(result.size == CGSize(width: 144, height: 68))
        #expect(result.maxScrollOffset == 0)
    }

    @Test func emptyDockKeepsASize() {
        #expect(layout([]).size == CGSize(width: 68, height: 68))
    }

    @Test func scrollsWithoutAutoFit() {
        let result = layout(Array(repeating: false, count: 10), maxLength: 300)
        #expect(result.iconSize == 48)
        #expect(result.size.width == 300)
        #expect(result.maxScrollOffset == result.contentLength - 300)
        #expect(result.clampedScrollOffset(-5) == 0)
        #expect(result.clampedScrollOffset(10_000) == result.maxScrollOffset)
    }

    @Test func autoFitShrinksIcons() {
        let result = layout(Array(repeating: false, count: 10), maxLength: 400, autoFit: true)
        #expect(result.iconSize == 30)
        #expect(result.contentLength <= 400)
        #expect(result.size.height == 50)
    }

    @Test func autoFitStopsAtSmallestSizeAndScrolls() {
        let result = layout(Array(repeating: false, count: 40), maxLength: 400, autoFit: true)
        #expect(result.iconSize == 24)
        #expect(result.maxScrollOffset > 0)
    }

    @Test func autoFitNeverEnlarges() {
        #expect(layout([false], iconSize: 32, autoFit: true).iconSize == 32)
    }

    @Test func hitTestingAndInsertion() {
        let result = layout([false, false])
        #expect(result.index(at: 20) == 0)
        #expect(result.index(at: 80) == 1)
        #expect(result.index(at: 500) == nil)
        #expect(result.insertionIndex(at: 0) == 0)
        #expect(result.insertionIndex(at: 60) == 1)
        #expect(result.insertionIndex(at: 500) == 2)
    }

    @Test func movingInsertingAndRemovingItems() {
        let items = (0..<3).map { DockItem(kind: .folder(path: "/\($0)")) }
        var document = DockyDocument(items: items)
        document.moveItem(items[0].id, to: 2)
        #expect(document.items == [items[1], items[2], items[0]])
        document.moveItem(items[0].id, to: -1)
        #expect(document.items == items)
        let separator = DockItem(kind: .separator)
        document.insert([separator], at: 99)
        #expect(document.items.last == separator)
        document.removeItem(separator.id)
        #expect(document.items == items)
    }

    @Test func arrangementSettingsAreClampedAndDefaulted() throws {
        let data = Data(#"{"maxLength": 5, "bottomMargin": -3}"#.utf8)
        let settings = try JSONDecoder().decode(DockBarSettings.self, from: data)
        #expect(settings.maxLength == 1)
        #expect(settings.bottomMargin == 0)
        #expect(settings.autoFit)

        var changed = DockBarSettings()
        changed.maxLength = 0.01
        #expect(changed.maxLength == 0.2)
        changed.autoFit = false
        let encoded = try JSONEncoder().encode(changed)
        #expect(try JSONDecoder().decode(DockBarSettings.self, from: encoded) == changed)
    }

    @Test func insertionMarkerSitsBetweenItems() {
        let result = layout([false, true, false])
        #expect(result.insertionMarker(for: 0) == 10)
        #expect(result.insertionMarker(for: 1) == 62)
        #expect(result.insertionMarker(for: 2) == 82)
        #expect(result.insertionMarker(for: 3) == 134)
        #expect(result.insertionMarker(for: 9) == 134)
        #expect(layout([]).insertionMarker(for: 0) == 10)
    }
}
