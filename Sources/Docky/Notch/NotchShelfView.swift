import AppKit
import DockyCore
import SwiftUI

struct NotchShelfView: View {
    let state: NotchState

    var body: some View {
        let shelf = state.model.shelf
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(shelf.shelf.entries) { entry in
                        item(entry)
                    }
                }
                .padding(.horizontal, 4)
            }
            VStack(spacing: 8) {
                button("dot.radiowaves.left.and.right", "notch.airDrop") {
                    ShelfService.share(shelf.shelf.entries.compactMap(\.url), from: NSApp.keyWindow?.contentView)
                }
                button("xmark", "notch.shelf.clear") { shelf.change { $0.removeAll() } }
            }
        }
    }

    private func button(_ symbol: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 34, height: 28)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(AppearanceTab.name(key))
        .accessibilityLabel(Text(verbatim: AppearanceTab.name(key)))
    }

    @ViewBuilder private func item(_ entry: ShelfEntry) -> some View {
        let url = entry.url
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url?.path(percentEncoded: false) ?? entry.path))
                .resizable().scaledToFit().frame(width: 52, height: 52)
                .opacity(url == nil ? 0.35 : 1)
            Text(verbatim: URL(filePath: url?.path ?? entry.path).lastPathComponent)
                .font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 76)
        }
        .padding(6)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            if let url { FileDragSource(url: url) { NSWorkspace.shared.open(url) } }
        }
        .contextMenu {
            if let url {
                Button { NSWorkspace.shared.open(url) } label: { Text("menu.open", bundle: .docky) }
                Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                    Text("menu.showInFinder", bundle: .docky)
                }
                Button { ShelfService.share([url], from: NSApp.keyWindow?.contentView) } label: {
                    Text("notch.airDrop", bundle: .docky)
                }
            }
            Button { state.model.shelf.change { $0.remove(entry.id) } } label: { Text("menu.remove", bundle: .docky) }
        }
    }
}

/// Zieht eine Datei heraus, ausdrücklich nur als Kopie oder Verknüpfung, damit das Ziel sie
/// nicht verschiebt.
struct FileDragSource: NSViewRepresentable {
    let url: URL
    let open: () -> Void

    func makeNSView(context: Context) -> SourceView { SourceView() }

    func updateNSView(_ view: SourceView, context: Context) {
        view.url = url
        view.open = open
    }

    final class SourceView: NSView, NSDraggingSource {
        var url: URL?
        var open: () -> Void = {}
        private var start: NSEvent?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        // Rechtsklicks gehören dem Kontextmenü darunter.
        override func hitTest(_ point: NSPoint) -> NSView? {
            NSApp.currentEvent?.type == .rightMouseDown ? nil : super.hitTest(point)
        }

        override func mouseDown(with event: NSEvent) { start = event }

        override func mouseDragged(with event: NSEvent) {
            guard let url, let start,
                  hypot(event.locationInWindow.x - start.locationInWindow.x,
                        event.locationInWindow.y - start.locationInWindow.y) > 4
            else { return }
            self.start = nil
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
            let point = convert(event.locationInWindow, from: nil)
            item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: icon)
            beginDraggingSession(with: [item], event: start, source: self)
        }

        override func mouseUp(with event: NSEvent) {
            if start != nil { open() }
            start = nil
        }

        func draggingSession(
            _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            [.copy, .link]
        }
    }
}

/// Ziele, während Dateien über der Notch schweben.
struct NotchDropZones: View {
    let state: NotchState

    var body: some View {
        HStack(spacing: 10) {
            NotchDropZone(symbol: "tray.and.arrow.down.fill", title: "notch.tab.shelf") { urls in
                state.model.shelf.change { $0.add(urls) }
                state.tab = .shelf
            }
            NotchDropZone(symbol: "dot.radiowaves.left.and.right", title: "notch.airDrop") { urls in
                ShelfService.share(urls, from: NSApp.keyWindow?.contentView)
            }
            NotchDropZone(symbol: "pin.fill", title: "notch.pin") { urls in
                state.pin(urls)
                state.tab = .home
            }
        }
    }
}

private struct NotchDropZone: View {
    let symbol: String
    let title: String
    let drop: ([URL]) -> Void

    var body: some View {
        DropArea { targeted in
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 24))
                Text(verbatim: AppearanceTab.name(title)).font(.system(size: 12, weight: .medium))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(targeted ? 0.24 : 0.08), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.3), style: StrokeStyle(dash: [5, 4])))
        } drop: { drop($0) }
    }
}

/// Wie `dropDestination`, ohne `@State` für die Hervorhebung.
private struct DropArea<Content: View>: View {
    private let highlight = Highlight()
    @ViewBuilder let content: (Bool) -> Content
    let drop: ([URL]) -> Void

    @MainActor @Observable final class Highlight { var isOn = false }

    init(@ViewBuilder content: @escaping (Bool) -> Content, drop: @escaping ([URL]) -> Void) {
        self.content = content
        self.drop = drop
    }

    var body: some View {
        content(highlight.isOn)
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                drop(files)
                return true
            } isTargeted: { highlight.isOn = $0 }
    }
}
