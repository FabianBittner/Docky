import Foundation
import Testing
@testable import DockyCore

struct LauncherWidgetTests {
    private func widget(_ column: Int, _ row: Int, _ size: LauncherWidgetSize, page: Int = 0) -> LauncherWidget {
        LauncherWidget(page: page, column: column, row: row, size: size, content: .image(file: nil))
    }

    @Test func appsFlowAroundWidgets() {
        let pages = LauncherPaging.pages(itemCount: 7, widgets: [widget(0, 0, .large)], columns: 3, rows: 3)
        #expect(pages.count == 2)
        #expect(pages[0].items[GridCell(2, 0)] == 0)
        #expect(pages[0].items[GridCell(2, 1)] == 1)
        #expect(pages[0].items[GridCell(0, 2)] == 2)
        #expect(pages[0].items.count == 5)
        #expect(pages[1].items.count == 2)
    }

    @Test func overlapsAndOversizeAreResolved() {
        let widgets = [widget(0, 0, .large), widget(1, 1, .large), widget(9, 9, .small)]
        let pages = LauncherPaging.pages(itemCount: 0, widgets: widgets, columns: 2, rows: 2)
        #expect(pages.map(\.widgets.count) == [1, 1, 1])
        let tiny = LauncherPaging.pages(itemCount: 0, widgets: [widget(0, 0, .large)], columns: 1, rows: 1)
        #expect(tiny[0].widgets[0].size == .small)
    }

    @Test func widgetOnLaterPageKeepsPagesBefore() {
        let pages = LauncherPaging.pages(itemCount: 1, widgets: [widget(0, 0, .small, page: 2)], columns: 2, rows: 2)
        #expect(pages.count == 3)
        #expect(pages[0].items.count == 1)
    }

    @Test func addAndMove() throws {
        var layout = LauncherLayout()
        layout.addWidget(.quote(text: "a", color: RGBA(hex: 0)), size: .wide, page: 0, columns: 4, rows: 2)
        layout.addWidget(.image(file: nil), size: .wide, page: 0, columns: 4, rows: 2)
        #expect(layout.widgets.map(\.column) == [0, 2])
        let second = layout.widgets[1].id
        let blocked = layout.moveWidget(second, to: GridCell(1, 0), page: 0, columns: 4, rows: 2)
        #expect(!blocked)
        let moved = layout.moveWidget(second, to: GridCell(3, 1), page: 0, columns: 4, rows: 2)
        #expect(moved)
        #expect(layout.widgets[1].column == 2 && layout.widgets[1].row == 1)
        let data = try JSONEncoder().encode(layout)
        #expect(try JSONDecoder().decode(LauncherLayout.self, from: data) == layout)
    }

    @Test func dockWidgetContentRoundTrips() throws {
        let content = LauncherWidgetContent.dock(DockItem(kind: .widget(.clock(ClockOptions(style: .analog)))))
        #expect(try JSONDecoder().decode(LauncherWidgetContent.self, from: JSONEncoder().encode(content)) == content)
    }
}
