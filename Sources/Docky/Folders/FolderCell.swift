import AppKit
import QuickLookThumbnailing

/// Symbol mit Name im Ordnerfenster. Was Klicken und Ziehen bewirken, bestimmt das Raster.
final class FolderCell: NSView, NSDraggingSource {
    static let size = NSSize(width: 92, height: 94)
    private static let iconSize: CGFloat = 52

    private let imageView = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var pressed: NSPoint?
    private var isDragging = false

    var onClick: (() -> Void)?
    var makeMenu: (() -> NSMenu?)?
    /// Datei, die sich herausziehen lässt.
    var draggableFile: URL?
    /// Verschieben innerhalb des Rasters: Punkt im Raster, `true` beim Loslassen.
    var onMove: ((NSPoint, Bool) -> Void)?

    var isHighlighted = false {
        didSet {
            layer?.backgroundColor = isHighlighted
                ? NSColor.controlAccentColor.withAlphaComponent(0.35).cgColor : nil
        }
    }

    init(title: String, icon: NSImage) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        wantsLayer = true
        layer?.cornerRadius = 10

        imageView.image = icon
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.frame = NSRect(
            x: (Self.size.width - Self.iconSize) / 2, y: 34,
            width: Self.iconSize, height: Self.iconSize
        )
        imageView.unregisterDraggedTypes()
        addSubview(imageView)

        label.stringValue = title
        label.font = .systemFont(ofSize: 11)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2
        label.cell?.wraps = true
        label.cell?.truncatesLastVisibleLine = true
        label.frame = NSRect(x: 3, y: 3, width: Self.size.width - 6, height: 29)
        addSubview(label)

        toolTip = title
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Ersetzt das Dateisymbol durch ein Vorschaubild, sobald eines da ist.
    func loadThumbnail(for url: URL) {
        let side = Self.iconSize
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: side, height: side),
            scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
            guard let image = result?.cgImage else { return }
            Task { @MainActor in
                self?.imageView.image = NSImage(cgImage: image, size: .zero)
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        pressed = event.locationInWindow
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressed else { return }
        let location = event.locationInWindow
        guard isDragging || hypot(location.x - pressed.x, location.y - pressed.y) >= 4 else { return }
        if let draggableFile {
            self.pressed = nil
            let item = NSDraggingItem(pasteboardWriter: draggableFile as NSURL)
            item.setDraggingFrame(imageView.frame, contents: imageView.image)
            beginDraggingSession(with: [item], event: event, source: self)
        } else if let superview, onMove != nil {
            isDragging = true
            alphaValue = 0.6
            onMove?(superview.convert(location, from: nil), false)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            pressed = nil
            isDragging = false
        }
        if isDragging, let superview {
            alphaValue = 1
            onMove?(superview.convert(event.locationInWindow, from: nil), true)
        } else if pressed != nil, bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        // Im Ziel gilt dasselbe wie beim Ziehen aus einem Finder-Fenster.
        context == .outsideApplication ? [.copy, .move, .link, .generic] : []
    }
}
