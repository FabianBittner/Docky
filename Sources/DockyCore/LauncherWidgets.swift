import Foundation

/// Größe eines Widgets in Rasterfeldern.
public enum LauncherWidgetSize: String, Codable, CaseIterable, Sendable {
    case small, wide, large

    public var columns: Int { self == .small ? 1 : 2 }
    public var rows: Int { self == .large ? 2 : 1 }
}

public enum PhotoShape: String, Codable, CaseIterable, Sendable {
    case circle, heart, star, hexagon, blob
}

public enum LauncherWidgetContent: Codable, Equatable, Sendable {
    /// Eines der Dock-Widgets (Uhr, Kalender, Wetter, Musik, GIF, Tage bis, Notiz, Himmel).
    case dock(DockItem)
    case image(file: String?)
    case photoShape(file: String?, shape: PhotoShape)
    /// Stimmungslicht.
    case lamp(color: RGBA, brightness: Double, isOn: Bool)
    case quote(text: String, color: RGBA)

    /// Die Dock-Widgets, die es auch im Launcher gibt.
    public static let dockKinds: [WidgetKind] = [.clock, .calendar, .weather, .music, .gif, .dayCount, .note, .sky]
}

public struct LauncherWidget: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var page: Int
    public var column: Int
    public var row: Int
    public var size: LauncherWidgetSize
    public var content: LauncherWidgetContent

    public init(
        id: UUID = UUID(), page: Int = 0, column: Int = 0, row: Int = 0,
        size: LauncherWidgetSize = .wide, content: LauncherWidgetContent
    ) {
        self.id = id
        self.page = page
        self.column = column
        self.row = row
        self.size = size
        self.content = content
    }
}

public struct GridCell: Hashable, Sendable {
    public var column, row: Int
    public init(_ column: Int, _ row: Int) {
        self.column = column
        self.row = row
    }
}

/// Verteilt Widgets und Apps auf Seiten: Widgets haben feste Plätze, Apps füllen den Rest.
public enum LauncherPaging {
    public struct Page: Equatable, Sendable {
        /// Widgets mit ihrem tatsächlichen Platz.
        public var widgets: [LauncherWidget] = []
        /// Nummer des Eintrags je Feld.
        public var items: [GridCell: Int] = [:]
    }

    static func cells(of widget: LauncherWidget) -> [GridCell] {
        (0..<widget.size.rows).flatMap { row in
            (0..<widget.size.columns).map { GridCell(widget.column + $0, widget.row + row) }
        }
    }

    /// Erster freier Platz in Leserichtung.
    public static func freeSpot(
        _ size: LauncherWidgetSize, occupied: Set<GridCell>, columns: Int, rows: Int
    ) -> GridCell? {
        guard size.columns <= columns, size.rows <= rows else { return nil }
        for row in 0...(rows - size.rows) {
            for column in 0...(columns - size.columns) {
                let probe = LauncherWidget(column: column, row: row, size: size, content: .image(file: nil))
                if occupied.isDisjoint(with: cells(of: probe)) { return GridCell(column, row) }
            }
        }
        return nil
    }

    /// Setzt Widgets auf ihre Seiten; was im jetzigen Raster nicht passt, rückt auf freie Plätze.
    static func arranged(_ widgets: [LauncherWidget], columns: Int, rows: Int) -> [Int: [LauncherWidget]] {
        var result: [Int: [LauncherWidget]] = [:]
        var occupied: [Int: Set<GridCell>] = [:]
        for var widget in widgets {
            if widget.size.columns > columns || widget.size.rows > rows { widget.size = .small }
            var page = max(0, widget.page)
            widget.column = min(max(widget.column, 0), columns - widget.size.columns)
            widget.row = min(max(widget.row, 0), rows - widget.size.rows)
            while !occupied[page, default: []].isDisjoint(with: cells(of: widget)) {
                if let spot = freeSpot(widget.size, occupied: occupied[page, default: []], columns: columns, rows: rows) {
                    widget.column = spot.column
                    widget.row = spot.row
                } else {
                    page += 1
                }
            }
            widget.page = page
            occupied[page, default: []].formUnion(cells(of: widget))
            result[page, default: []].append(widget)
        }
        return result
    }

    public static func pages(itemCount: Int, widgets: [LauncherWidget], columns: Int, rows: Int) -> [Page] {
        guard columns > 0, rows > 0 else { return [Page()] }
        let arranged = arranged(widgets, columns: columns, rows: rows)
        let lastWidgetPage = arranged.keys.max() ?? 0
        var pages: [Page] = []
        var next = 0
        repeat {
            var page = Page(widgets: arranged[pages.count] ?? [])
            let taken = Set(page.widgets.flatMap(cells))
            for row in 0..<rows {
                for column in 0..<columns where next < itemCount && !taken.contains(GridCell(column, row)) {
                    page.items[GridCell(column, row)] = next
                    next += 1
                }
            }
            pages.append(page)
        } while next < itemCount || pages.count <= lastWidgetPage
        return pages
    }
}

extension LauncherLayout {
    /// Legt ein Widget auf den ersten freien Platz ab der gewünschten Seite.
    public mutating func addWidget(
        _ content: LauncherWidgetContent, size: LauncherWidgetSize, page: Int, columns: Int, rows: Int
    ) {
        widgets.append(LauncherWidget(page: page, size: size, content: content))
        // Den berechneten Platz festhalten.
        let placed = LauncherPaging.arranged(widgets, columns: columns, rows: rows).values.flatMap { $0 }
        if let spot = placed.first(where: { $0.id == widgets.last?.id }) { widgets[widgets.count - 1] = spot }
    }

    /// Verschiebt auf ein Feld; überlappt es ein anderes Widget, bleibt alles wie es ist.
    @discardableResult
    public mutating func moveWidget(
        _ id: UUID, to cell: GridCell, page: Int, columns: Int, rows: Int
    ) -> Bool {
        guard let index = widgets.firstIndex(where: { $0.id == id }) else { return false }
        var moved = widgets[index]
        moved.page = page
        moved.column = min(max(cell.column, 0), max(columns - moved.size.columns, 0))
        moved.row = min(max(cell.row, 0), max(rows - moved.size.rows, 0))
        let others = widgets.filter { $0.id != id && $0.page == page }
        let taken = Set(others.flatMap(LauncherPaging.cells))
        guard taken.isDisjoint(with: LauncherPaging.cells(of: moved)) else { return false }
        widgets[index] = moved
        return true
    }
}
