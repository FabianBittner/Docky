import AppKit
import DockyCore

/// Raster der Einträge eines Ordners. Nimmt Dateien an, die auf Apps gezogen werden.
final class FolderGridView: NSView {
    static let padding: CGFloat = 10

    private(set) var cells: [FolderCell] = []
    private let columns: Int
    /// Für Zellen, die Dateien annehmen: der Index und die Dateien.
    var onDropOnCell: ((Int, [URL]) -> Void)?
    var acceptsFiles = false
    var onDragging: ((Bool) -> Void)?

    override var isFlipped: Bool { true }

    init(cells: [FolderCell], columns: Int) {
        self.cells = cells
        self.columns = max(columns, 1)
        let rows = max((cells.count + self.columns - 1) / self.columns, 1)
        super.init(frame: NSRect(
            x: 0, y: 0,
            width: CGFloat(self.columns) * FolderCell.size.width + 2 * Self.padding,
            height: CGFloat(rows) * FolderCell.size.height + 2 * Self.padding
        ))
        for (index, cell) in cells.enumerated() {
            cell.setFrameOrigin(NSPoint(
                x: Self.padding + CGFloat(index % self.columns) * FolderCell.size.width,
                y: Self.padding + CGFloat(index / self.columns) * FolderCell.size.height
            ))
            addSubview(cell)
        }
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Platz im Raster, der dem Punkt am nächsten ist.
    func index(near point: NSPoint) -> Int {
        let column = min(max(Int((point.x - Self.padding) / FolderCell.size.width), 0), columns - 1)
        let row = max(Int((point.y - Self.padding) / FolderCell.size.height), 0)
        return min(row * columns + column, max(cells.count - 1, 0))
    }

    private func cellIndex(for info: any NSDraggingInfo) -> Int? {
        let point = convert(info.draggingLocation, from: nil)
        return cells.firstIndex { $0.frame.contains(point) }
    }

    private func highlight(_ index: Int?) {
        for (other, cell) in cells.enumerated() { cell.isHighlighted = other == index }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onDragging?(true)
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let index = acceptsFiles ? cellIndex(for: sender) : nil
        highlight(index)
        guard index != nil else { return [] }
        return DockContainerView.operation(for: sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        highlight(nil)
        onDragging?(false)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        highlight(nil)
        onDragging?(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let files = DockContainerView.fileURLs(sender)
        guard acceptsFiles, !files.isEmpty, let index = cellIndex(for: sender) else { return false }
        onDropOnCell?(index, files)
        return true
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        highlight(nil)
        onDragging?(false)
    }
}
