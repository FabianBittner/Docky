import AppKit
import DockyCore
import Observation
import QuickLookThumbnailing
import SwiftUI

@MainActor @Observable
final class ClipboardPanelState {
    var filter = ClipFilter.recent
    var query = ""
    private(set) var screenshots: [URL] = []
    private(set) var screenshotsFailed = false
    private(set) var thumbnails: [URL: NSImage] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?

    func loadScreenshots(from folder: URL) {
        loading?.cancel()
        let onlyScreenshots = ScreenshotFolder.isMixed(folder)
        loading = Task { [weak self] in
            // Nicht auf dem Haupt-Thread: macOS fragt dabei unter Umständen nach der Berechtigung.
            let result = await Task.detached {
                Result { try ScreenshotListing.load(folder, onlyScreenshots: onlyScreenshots) }
            }.value
            guard let self, !Task.isCancelled else { return }
            screenshots = (try? result.get()) ?? []
            screenshotsFailed = (try? result.get()) == nil
        }
    }

    func loadThumbnail(_ url: URL) {
        guard thumbnails[url] == nil else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 180, height: 110), scale: 2, representationTypes: .thumbnail
        )
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] result, _ in
            guard let image = result?.cgImage else { return }
            Task { @MainActor in
                self?.thumbnails[url] = NSImage(cgImage: image, size: .zero)
            }
        }
    }
}

struct ClipboardView: View {
    static let size = CGSize(width: 600, height: 440)

    let model: AppModel
    @Bindable var state: ClipboardPanelState
    let close: () -> Void
    let showSettings: () -> Void
    @FocusState private var searchFocused: Bool

    private var service: ClipboardService { model.widgets.clipboard }

    var body: some View {
        VStack(spacing: 10) {
            header
            filters
            if let problem = service.accessProblem, model.document.settings.clipboard.isEnabled {
                accessHint(problem)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            footer
        }
        .padding(14)
        .frame(width: Self.size.width, height: Self.size.height)
        .onAppear { searchFocused = true }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(String(localized: "clipboard.search", bundle: .docky), text: $state.query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($searchFocused)
        }
        .padding(10)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private var filters: some View {
        HStack(spacing: 4) {
            ForEach(ClipFilter.allCases, id: \.self) { filter in
                Button {
                    state.filter = filter
                    if filter == .screenshots { loadScreenshots() }
                } label: {
                    Text(verbatim: title(filter))
                        .font(.callout)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            state.filter == filter ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.07)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func title(_ filter: ClipFilter) -> String {
        let key = "clipboard.filter." + filter.rawValue
        return String(localized: String.LocalizationValue(key), bundle: .docky)
    }

    @ViewBuilder private var content: some View {
        if state.filter == .screenshots {
            let shots = state.screenshots.filter {
                ClipHistory.matches([$0.lastPathComponent], query: state.query)
            }
            if state.screenshotsFailed {
                message("clipboard.screenshots.unreadable")
            } else if shots.isEmpty {
                message("clipboard.screenshots.empty")
            } else {
                grid { ForEach(shots, id: \.self) { screenshotCard($0) } }
            }
        } else if !model.document.settings.clipboard.isEnabled, service.history.entries.isEmpty {
            disabled
        } else {
            let entries = service.history.filtered(state.filter, query: state.query)
            if entries.isEmpty {
                message("clipboard.empty")
            } else {
                grid { ForEach(entries) { card($0) } }
            }
        }
    }

    private func grid(@ViewBuilder _ cards: () -> some View) -> some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                cards()
            }
        }
    }

    private func message(_ key: LocalizedStringKey) -> some View {
        Text(key, bundle: .docky).foregroundStyle(.secondary).multilineTextAlignment(.center)
    }

    private var disabled: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.on.clipboard").font(.system(size: 34))
            Text("clipboard.disabled", bundle: .docky)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 380)
            Button {
                model.document.settings.clipboard.isEnabled = true
            } label: {
                Text("clipboard.enable", bundle: .docky)
            }
        }
    }

    private func accessHint(_ problem: ClipboardService.AccessProblem) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle")
            Text(problem == .denied ? "clipboard.access.denied" : "clipboard.access.asks", bundle: .docky)
                .font(.caption)
            Spacer()
            Button {
                SystemActions.openPrivacy("Privacy_Pasteboard")
            } label: {
                Text("folder.openPrivacy", bundle: .docky)
            }
            .controlSize(.small)
        }
    }

    private func card(_ entry: ClipEntry) -> some View {
        Button {
            service.copy(entry)
            close()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                preview(entry)
                    .frame(maxWidth: .infinity, minHeight: 76, maxHeight: 76, alignment: .topLeading)
                    .clipped()
                Text(entry.date, format: .relative(presentation: .named))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .modifier(CardBackground())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            Button {
                service.toggleFavorite(entry.id)
            } label: {
                Image(systemName: entry.isFavorite ? "star.fill" : "star")
                    .foregroundStyle(entry.isFavorite ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary))
                    .padding(8)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("clipboard.favorite", bundle: .docky))
        }
        .onDrag { dragItem(entry) }
        .contextMenu {
            Button { service.copy(entry); close() } label: { Text("clipboard.copy", bundle: .docky) }
            Button { service.toggleFavorite(entry.id) } label: {
                Text(entry.isFavorite ? "clipboard.unfavorite" : "clipboard.favorite", bundle: .docky)
            }
            if entry.kind == .link, let url = URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                Button { close(); NSWorkspace.shared.open(url) } label: { Text("menu.open", bundle: .docky) }
            }
            if entry.kind == .files {
                Button {
                    close()
                    NSWorkspace.shared.activateFileViewerSelecting(entry.files.map { URL(filePath: $0) })
                } label: { Text("menu.showInFinder", bundle: .docky) }
            }
            Divider()
            Button(role: .destructive) { service.remove(entry.id) } label: {
                Text("clipboard.delete", bundle: .docky)
            }
        }
    }

    @ViewBuilder private func preview(_ entry: ClipEntry) -> some View {
        switch entry.kind {
        case .text:
            Text(verbatim: String(entry.text.prefix(300))).font(.callout).lineLimit(4)
        case .link:
            Label {
                Text(verbatim: entry.text.trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(4)
            } icon: {
                Image(systemName: "link")
            }
            .font(.callout)
        case .color:
            VStack(alignment: .leading, spacing: 5) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(color(entry.text))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.2)))
                Text(verbatim: entry.text).font(.caption.monospaced()).lineLimit(1)
            }
        case .image:
            if let url = entry.imageName.flatMap(service.store.imageURL) {
                thumbnail(url)
            }
        case .files:
            VStack(alignment: .leading, spacing: 3) {
                ForEach(entry.files.prefix(3), id: \.self) { path in
                    HStack(spacing: 5) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18)
                        Text(verbatim: URL(filePath: path).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    }
                }
                if entry.files.count > 3 { Text(verbatim: "+\(entry.files.count - 3)").foregroundStyle(.secondary) }
            }
            .font(.callout)
        }
    }

    private func color(_ text: String) -> Color {
        guard let c = ClipRules.components(ofColor: text) else { return .clear }
        return Color(.sRGB, red: c[0], green: c[1], blue: c[2], opacity: c[3])
    }

    private func thumbnail(_ url: URL) -> some View {
        Group {
            if let image = state.thumbnails[url] {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").font(.title).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { state.loadThumbnail(url) }
    }

    private func dragItem(_ entry: ClipEntry) -> NSItemProvider {
        switch entry.kind {
        case .text, .color:
            return NSItemProvider(object: entry.text as NSString)
        case .link:
            if let url = URL(string: entry.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return NSItemProvider(object: url as NSURL)
            }
            return NSItemProvider(object: entry.text as NSString)
        case .image:
            let url = entry.imageName.flatMap(service.store.imageURL)
            return url.flatMap(NSItemProvider.init(contentsOf:)) ?? NSItemProvider()
        case .files:
            // SwiftUI zieht je Karte ein Objekt; bei mehreren Dateien die erste.
            return entry.files.first.flatMap { NSItemProvider(contentsOf: URL(filePath: $0)) }
                ?? NSItemProvider()
        }
    }

    private func screenshotCard(_ url: URL) -> some View {
        Button {
            AppActions.copy(file: url)
            close()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                thumbnail(url).frame(height: 76)
                Text(verbatim: url.lastPathComponent)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .modifier(CardBackground())
        }
        .buttonStyle(.plain)
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button { AppActions.copy(file: url); close() } label: { Text("clipboard.copy", bundle: .docky) }
            Button { close(); AppActions.openFile(url) } label: { Text("menu.open", bundle: .docky) }
            Button { close(); NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                Text("menu.showInFinder", bundle: .docky)
            }
            Divider()
            Button(role: .destructive) {
                AppActions.moveToTrash(url)
                loadScreenshots()
            } label: { Text("menu.moveToTrash", bundle: .docky) }
        }
    }

    private var footer: some View {
        HStack {
            Button {
                close()
                showSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel(Text("menu.settings", bundle: .docky))
            if !model.document.settings.clipboard.isEnabled, !service.history.entries.isEmpty {
                Button {
                    model.document.settings.clipboard.isEnabled = true
                } label: {
                    Text("clipboard.enable", bundle: .docky)
                }
            }
            Spacer()
            if state.filter != .screenshots {
                Text("clipboard.count \(service.history.entries.count)", bundle: .docky)
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    close()
                    service.confirmRemoveAll()
                } label: {
                    Text("clipboard.clear", bundle: .docky)
                }
                .disabled(service.history.entries.isEmpty)
            }
        }
    }

    private func loadScreenshots() {
        state.loadScreenshots(
            from: ScreenshotFolder.url(model.document.settings.clipboard.screenshotFolder)
        )
    }
}

private struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}
