import AppKit
import DockyCore
import SwiftUI

/// Die flache Leiste: ein Streifen am Rand mit kleinen Anzeigen, aus dem sich der Eintrag unter dem
/// Zeiger als Karte herauswölbt. Maße und Verschiebungen kommen aus `SlimExpansion`.
struct SlimDockView: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let state: DockState
    /// Zeichnet mit Beispieldaten, für Screenshots.
    var isPreview = false

    var body: some View {
        let position = state.settings.position
        // Die Fläche bleibt gleich groß, auch wenn das Fenster wächst oder schrumpft: Am Rand
        // ausgerichtet und entlang der Leiste mittig steht der Streifen immer an derselben Stelle.
        Color.clear.overlay(alignment: Self.edge(position)) { canvas(position) }
    }

    private static func edge(_ position: DockPosition) -> Alignment {
        switch position {
        case .left: .leading
        case .right: .trailing
        case .top: .top
        case .bottom: .bottom
        }
    }

    private func canvas(_ position: DockPosition) -> some View {
        let reach = state.slimReach
        let length = state.isVertical ? state.size.height : state.size.width
        let size = state.isVertical
            ? CGSize(width: reach.across, height: length + 2 * reach.along)
            : CGSize(width: length + 2 * reach.along, height: reach.across)
        let bar = state.bar ?? DockBar()
        let expansion = state.expansion ?? SlimExpansion(layout: state.layout, index: nil, length: 0)
        let shape = SlimShape(
            outline: outline(expansion, margin: reach.along), position: position
        )
        return ZStack(alignment: .topLeading) {
            Color.clear
            glyphs(expansion, margin: reach.along, size: size)
            if let expanded = state.expanded, let card = expansion.card {
                let across = state.card(of: expanded).across
                cardContent(expanded)
                    .frame(
                        width: state.isVertical ? across : card.upperBound - card.lowerBound,
                        height: state.isVertical ? card.upperBound - card.lowerBound : across
                    )
                    .position(point(
                        (card.lowerBound + card.upperBound) / 2 + reach.along,
                        state.thickness + SlimBar.cardGap + across / 2, in: size
                    ))
                    .id(expanded.id)
                    // Der Inhalt erscheint erst, wenn die Form fast steht.
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.22)),
                        removal: .opacity.animation(.easeIn(duration: 0.07))
                    ))
                pin(expanded, card: card, margin: reach.along, size: size)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .dockSurface(
            in: shape, theme: state.model.document.theme(for: bar),
            background: state.model.document.dockBackground(for: bar), images: state.model.backgrounds
        )
        .animation(reducesMotion ? nil : .spring(duration: 0.55, bounce: 0.26), value: expansion)
    }

    /// Das Pin-Symbol in der Ecke der Zunge; gepinnt in der Akzentfarbe. Geklickt wird im `DockContainerView`.
    private func pin(_ entry: DockEntry, card: ClosedRange<CGFloat>, margin: CGFloat, size: CGSize) -> some View {
        let rect = SlimBar.pinRect(card: card, depth: state.depth, isVertical: state.isVertical)
        let isPinned = state.pinned == entry.id
        return Image(systemName: isPinned ? "pin.fill" : "pin")
            .font(.system(size: 12, weight: .light))
            .foregroundStyle(isPinned ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            .rotationEffect(.degrees(isPinned ? 0 : 45))
            .frame(width: SlimBar.pinSize, height: SlimBar.pinSize)
            .position(point(
                (rect.along.lowerBound + rect.along.upperBound) / 2 + margin,
                (rect.across.lowerBound + rect.across.upperBound) / 2, in: size
            ))
            .id(entry.id)
            .animation(.easeOut(duration: 0.2), value: isPinned)
            .transition(.asymmetric(
                insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.22)),
                removal: .opacity.animation(.easeIn(duration: 0.07))
            ))
            .accessibilityLabel(Text(verbatim: String(localized: "slim.pin", bundle: .docky)))
    }

    /// Die Karte wächst aus dem Streifen, nicht aus ihrer Mitte.
    private func cardAnchor(_ card: ClosedRange<CGFloat>, margin: CGFloat, size: CGSize) -> UnitPoint {
        let middle = (card.lowerBound + card.upperBound) / 2 + margin
        let base = point(middle, state.thickness + SlimBar.cardGap, in: size)
        return UnitPoint(x: base.x / max(size.width, 1), y: base.y / max(size.height, 1))
    }

    private func outline(_ expansion: SlimExpansion, margin: CGFloat) -> SlimOutline {
        let strip = expansion.strip
        let card = expansion.card ?? state.restingCard ?? strip
        return SlimOutline(
            start: strip.lowerBound + margin, end: strip.upperBound + margin,
            cardStart: card.lowerBound + margin, cardEnd: card.upperBound + margin,
            depth: state.depth, thickness: state.thickness
        )
    }

    /// Eine Stelle entlang und quer zur Leiste, Ursprung oben links.
    private func point(_ along: CGFloat, _ across: CGFloat, in size: CGSize) -> CGPoint {
        switch state.settings.position {
        case .left: CGPoint(x: across, y: along)
        case .right: CGPoint(x: size.width - across, y: along)
        case .top: CGPoint(x: along, y: across)
        case .bottom: CGPoint(x: along, y: size.height - across)
        }
    }

    // MARK: - Streifen

    private func glyphs(_ expansion: SlimExpansion, margin: CGFloat, size: CGSize) -> some View {
        let layout = state.layout
        return ForEach(Array(zip(state.entries, layout.frames).enumerated()), id: \.element.0.id) { index, pair in
            let (entry, frame) = pair
            let drag = state.drag.flatMap { entry.id == .item($0.id) ? $0 : nil }
            let length = layout.along(frame).width
            let rest = layout.along(frame).minX - state.scrollOffset
            let along = drag.map { $0.position - $0.grabOffset } ?? rest
            let isOpen = expansion.index == index
            glyph(entry)
                .frame(
                    width: state.isVertical ? layout.iconSize : length,
                    height: state.isVertical ? length : layout.iconSize
                )
                .background {
                    if state.dropTarget == entry.id
                        || state.drag?.mergeTarget.map(DockEntry.ID.item) == entry.id {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.tint.opacity(0.5)).padding(-3)
                    }
                }
                .scaleEffect(isOpen ? 0.6 : drag == nil ? 1 : 1.15)
                .opacity(isOpen ? 0 : 1)
                .position(point(along + length / 2 + margin, state.thickness / 2, in: size))
                .zIndex(drag == nil ? 0 : 1)
            if entry.isRunning, !isOpen {
                let dot = layout.iconSize * 0.3
                Capsule()
                    .fill(.primary.opacity(0.75))
                    .frame(width: state.isVertical ? 2 : dot, height: state.isVertical ? dot : 2)
                    .position(point(along + length / 2 + margin, 1.75, in: size))
            }
        }
        .overlay(alignment: .topLeading) { marker(margin: margin, size: size) }
    }

    /// Die Einfügemarke, wenn ein Eintrag von einer anderen Leiste kommt.
    @ViewBuilder private func marker(margin: CGFloat, size: CGSize) -> some View {
        if let incoming = state.incoming {
            let along = state.layout.insertionMarker(for: incoming) - state.scrollOffset
            Capsule()
                .fill(.tint)
                .frame(
                    width: state.isVertical ? state.layout.iconSize : 3,
                    height: state.isVertical ? 3 : state.layout.iconSize
                )
                .position(point(along + margin, state.thickness / 2, in: size))
        }
    }

    @ViewBuilder private func glyph(_ entry: DockEntry) -> some View {
        let icon = state.layout.iconSize
        if entry.isSeparator {
            Capsule()
                .fill(.secondary.opacity(0.5))
                .frame(width: state.isVertical ? icon * 0.7 : 1, height: state.isVertical ? 1 : icon * 0.7)
        } else if icon < SlimBar.smallestIcon {
            // Zu schmal für Symbole: ein Strich je Eintrag.
            Capsule()
                .fill(entry.widget == nil ? AnyShapeStyle(.primary.opacity(0.55)) : AnyShapeStyle(.tint))
                .frame(width: state.isVertical ? 3 : icon * 1.6, height: state.isVertical ? icon * 1.6 : 3)
        } else if let widget = entry.widget {
            SlimGlyph(
                widget: widget, size: icon, hub: isPreview ? nil : state.widgets,
                design: state.model.document.settings.widgetDesign, isActive: isPreview || state.isVisible
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: DockEntryView.name(of: entry)))
        } else {
            symbol(entry, size: icon)
        }
    }

    private func symbol(_ entry: DockEntry, size: CGFloat) -> some View {
        DockEntryView(
            entry: entry, size: size, showLabel: false, icons: state.model.icons, systemTiles: state.systemTiles,
            runningIcons: entry.id == .runningFolder
                ? state.runningApps.prefix(9).map { NSWorkspace.shared.icon(forFile: $0.path) } : [],
            state: state, showsTile: false
        )
    }

    // MARK: - Karte

    @ViewBuilder private func cardContent(_ entry: DockEntry) -> some View {
        if let widget = entry.widget {
            WidgetView(
                widget: widget, size: state.tileSize,
                context: isPreview ? nil : WidgetContext(model: state.model, isActive: state.isVisible),
                isHovered: true,
                previewDesign: state.model.document.settings.widgetDesign,
                keepsWidth: true,
                isFlat: true
            )
        } else {
            label(entry)
        }
    }

    @ViewBuilder private func label(_ entry: DockEntry) -> some View {
        let icon = SlimBar.labelIcon(tile: state.tileSize)
        let text = SlimLabel(entry: entry, state: state)
        let lines = VStack(
            alignment: state.isVertical ? (state.settings.position == .right ? .trailing : .leading) : .center,
            spacing: 1
        ) {
            Text(verbatim: text.title).font(Font(SlimLabel.titleFont as CTFont))
            Text(verbatim: text.detail).font(Font(SlimLabel.detailFont as CTFont)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .frame(height: SlimBar.labelHeight)
        switch state.settings.position {
        case .left:
            HStack(spacing: SlimBar.labelGap) { symbol(entry, size: icon); lines }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, SlimBar.cardPadding)
        case .right:
            HStack(spacing: SlimBar.labelGap) { lines; symbol(entry, size: icon) }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, SlimBar.cardPadding)
        case .top, .bottom:
            VStack(spacing: 2) { symbol(entry, size: icon); lines }
        }
    }
}

/// Die zwei Zeilen neben einem Symbol auf der Karte.
@MainActor
struct SlimLabel {
    static let titleFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let detailFont = NSFont.systemFont(ofSize: 11)
    private static let maxWidth: CGFloat = 190

    let title: String
    let detail: String

    init(entry: DockEntry, state: DockState) {
        title = DockEntryView.name(of: entry)
        detail = Self.detail(entry, state: state)
    }

    var width: CGFloat {
        func measure(_ text: String, _ font: NSFont) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        return min(max(measure(title, Self.titleFont), measure(detail, Self.detailFont)) + 2, Self.maxWidth)
    }

    private static func detail(_ entry: DockEntry, state: DockState) -> String {
        if entry.app != nil {
            return entry.isRunning
                ? String(localized: "slim.app.running", bundle: .docky)
                : String(localized: "slim.app", bundle: .docky)
        }
        switch entry.content {
        case .runningFolder:
            return String(localized: "slim.apps \(state.runningApps.count)", bundle: .docky)
        case let .item(item):
            switch item.kind {
            case let .appFolder(_, apps): return String(localized: "slim.apps \(apps.count)", bundle: .docky)
            case let .folder(path), let .file(path):
                let parent = URL(filePath: path).deletingLastPathComponent().path(percentEncoded: false)
                return (parent as NSString).abbreviatingWithTildeInPath
            case .system(.trash):
                return state.systemTiles.trashIsFull
                    ? String(localized: "slim.trash.full", bundle: .docky)
                    : String(localized: "slim.trash.empty", bundle: .docky)
            case .system(.downloads), .system(.applications): return String(localized: "slim.folder", bundle: .docky)
            case .system(.clipboard): return String(localized: "slim.clipboard", bundle: .docky)
            case .system(.launcher): return String(localized: "slim.launcher", bundle: .docky)
            case .app, .separator, .widget: return ""
            }
        case .running, .runningSeparator: return ""
        }
    }
}

/// `SlimOutline` als Form. Alle Stellen sind animierbar, so gleitet die Karte zwischen Einträgen.
struct SlimShape: InsettableShape {
    var outline: SlimOutline
    let position: DockPosition

    var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>
    > {
        get {
            AnimatablePair(
                AnimatablePair(outline.start, outline.end),
                AnimatablePair(AnimatablePair(outline.cardStart, outline.cardEnd), outline.depth)
            )
        }
        set {
            outline.start = newValue.first.first
            outline.end = newValue.first.second
            outline.cardStart = newValue.second.first.first
            outline.cardEnd = newValue.second.first.second
            outline.depth = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        Path(outline.path(position: position, in: rect.size)).offsetBy(dx: rect.minX, dy: rect.minY)
    }

    /// Nur für die Kontur gebraucht; der Umriss ist schmal genug, um auf der Kante zu zeichnen.
    func inset(by amount: CGFloat) -> SlimShape { self }
}
