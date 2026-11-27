import DockyCore
import SwiftUI

enum LauncherResult: Identifiable {
    case calculation(String)
    case app(InstalledApp)
    case file(URL)
    case clip(ClipEntry)
    case emoji(Emoji)

    var id: String {
        switch self {
        case .calculation: "calculation"
        case let .app(app): app.path
        case let .file(url): url.path
        case let .clip(entry): entry.id.uuidString
        case let .emoji(emoji): "emoji." + emoji.character
        }
    }
}

/// Auswahl im Emoji-Modus ohne Suchtext.
enum EmojiSection: Hashable {
    case favorites, recent
    case category(EmojiCategory)
}

struct LauncherSearchField: View {
    @Bindable var state: LauncherState
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(text: $state.query) {
                    Text(verbatim: AppearanceTab.name("search.placeholder.\(state.searchMode.rawValue)"))
                }
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($focused)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.primary.opacity(0.12), in: Capsule())
            .frame(width: 460)
            Picker(selection: $state.searchMode) {
                ForEach(LauncherSearchMode.allCases, id: \.self) { mode in
                    Text(verbatim: AppearanceTab.name("search.mode.\(mode.rawValue)")).tag(mode)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        .onAppear { focused = true }
        .onChange(of: state.searchMode) { focused = true }
    }
}

struct LauncherResults: View {
    @Bindable var state: LauncherState

    var body: some View {
        let results = state.results
        VStack(spacing: 12) {
            if state.searchMode == .emoji, state.query.isEmpty { sections }
            if results.isEmpty {
                Text(verbatim: AppearanceTab.name(emptyKey))
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 40)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: state.searchMode == .emoji ? 4 : 8) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                                cell(result, highlighted: index == state.highlight)
                                    .id(result.id)
                                    .onTapGesture { state.activate(result) }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .onChange(of: state.highlight) { _, index in
                        if results.indices.contains(index) { proxy.scrollTo(results[index].id) }
                    }
                }
                .frame(maxWidth: width)
            }
            if state.searchMode == .files, !results.isEmpty {
                Text("search.files.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 4), count: state.columns)
    }

    private var width: CGFloat {
        switch state.searchMode {
        case .apps: 900
        case .emoji: 760
        case .files, .clipboard: 720
        }
    }

    private var emptyKey: String {
        switch state.searchMode {
        case .files: state.files.isSearching ? "search.searching" : state.query.count < 2 ? "search.files.start" : "search.nothing"
        case .clipboard where !state.model.document.settings.clipboard.isEnabled: "search.clipboard.off"
        default: "search.nothing"
        }
    }

    private var sections: some View {
        HStack(spacing: 6) {
            sectionButton(.favorites, symbol: "heart.fill", name: "emoji.favorites")
            sectionButton(.recent, symbol: "clock.fill", name: "emoji.recent")
            ForEach(EmojiCategory.allCases, id: \.self) { category in
                sectionButton(.category(category), symbol: Self.symbol(category), name: "emoji.\(category.rawValue)")
            }
        }
    }

    private func sectionButton(_ section: EmojiSection, symbol: String, name: String) -> some View {
        Button {
            state.emojiSection = section
            state.highlight = 0
        } label: {
            Image(systemName: symbol)
                .frame(width: 34, height: 28)
                .background(.primary.opacity(state.emojiSection == section ? 0.25 : 0), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .help(AppearanceTab.name(name))
        .accessibilityLabel(Text(verbatim: AppearanceTab.name(name)))
    }

    private static func symbol(_ category: EmojiCategory) -> String {
        switch category {
        case .smileys: "face.smiling"
        case .people: "person.fill"
        case .nature: "leaf.fill"
        case .food: "fork.knife"
        case .activities: "sportscourt.fill"
        case .travel: "car.fill"
        case .objects: "lightbulb.fill"
        case .symbols: "sum"
        case .flags: "flag.fill"
        }
    }

    private func highlightBackground(_ on: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12).fill(.primary.opacity(on ? 0.2 : 0.05))
    }

    @ViewBuilder private func cell(_ result: LauncherResult, highlighted: Bool) -> some View {
        switch result {
        case let .calculation(text):
            row(highlighted) {
                Image(systemName: "equal.circle.fill").font(.title)
                Text(verbatim: text).font(.title2.monospacedDigit())
                Spacer()
                Text("search.copyResult", bundle: .docky).foregroundStyle(.secondary)
            }
        case let .app(app):
            LauncherIcon(state: state, item: .app(app.path), iconSize: 56)
                .padding(.vertical, 8)
                .background(highlightBackground(highlighted))
                .contextMenu { LauncherItemMenu(state: state, item: .app(app.path)) }
        case let .file(url):
            row(highlighted) {
                Image(nsImage: state.icon(url.path(percentEncoded: false))).resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: url.lastPathComponent).lineLimit(1)
                    Text(verbatim: url.deletingLastPathComponent().path(percentEncoded: false))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                }
                Spacer()
            }
            .contextMenu { fileMenu(url) }
        case let .clip(entry):
            row(highlighted) {
                Image(systemName: entry.kind == .image ? "photo" : entry.kind == .files ? "doc" : entry.kind == .link ? "link" : "text.alignleft")
                    .frame(width: 24)
                if entry.kind == .image,
                   let url = entry.imageName.flatMap(state.model.widgets.clipboard.store.imageURL),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFit().frame(height: 40)
                } else {
                    Text(verbatim: entry.kind == .files
                         ? entry.files.map { URL(filePath: $0).lastPathComponent }.joined(separator: ", ")
                         : entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .lineLimit(2)
                }
                Spacer()
                if entry.isFavorite { Image(systemName: "star.fill").foregroundStyle(.yellow) }
            }
        case let .emoji(emoji):
            Text(verbatim: emoji.character)
                .font(.system(size: 30))
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(highlightBackground(highlighted))
                .help(emoji.name)
                .contextMenu {
                    Button { state.change { $0.toggleFavoriteEmoji(emoji.character) } } label: {
                        Text(state.layout.favoriteEmoji.contains(emoji.character) ? "emoji.unfavorite" : "emoji.favorite", bundle: .docky)
                    }
                }
        }
    }

    private func row(_ highlighted: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12, content: content)
            .foregroundStyle(state.titleColor)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(highlightBackground(highlighted))
            .contentShape(Rectangle())
    }

    @ViewBuilder private func fileMenu(_ url: URL) -> some View {
        Button { state.activate(.file(url)) } label: { Text("menu.open", bundle: .docky) }
        Button { state.reveal(url) } label: { Text("menu.showInFinder", bundle: .docky) }
        Button { state.preview(url) } label: { Text("search.quickLook", bundle: .docky) }
        Divider()
        Button { state.copyFile(url) } label: { Text("search.copyFile", bundle: .docky) }
        Button { state.copyText(url.lastPathComponent) } label: { Text("search.copyName", bundle: .docky) }
        Button { state.copyText(url.path(percentEncoded: false)) } label: { Text("search.copyPath", bundle: .docky) }
        Button { state.addFileToDock(url) } label: { Text("launcher.addToDock", bundle: .docky) }
        Divider()
        Button(role: .destructive) { state.confirmTrash(url) } label: { Text("search.trash", bundle: .docky) }
    }
}
