import DockyCore
import SwiftUI

struct LauncherView: View {
    @Bindable var state: LauncherState

    var body: some View {
        ZStack {
            LauncherBackground(state: state)
            // Klick ins Leere schließt.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { state.cancel() }
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first else { return false }
                    state.change { $0.moveToEnd([id]) }
                    return true
                }
            VStack(spacing: 16) {
                LauncherSearchField(state: state)
                if state.isShowingResults {
                    LauncherResults(state: state)
                } else {
                    LauncherToolbar(state: state)
                    switch state.viewMode {
                    case .grid: LauncherGrid(state: state)
                    case .categories: LauncherCategories(state: state)
                    }
                }
            }
            .padding(.top, state.topInset + 20)
            .padding(.bottom, 28)
            .disabled(state.openFolder != nil)
            .opacity(state.openFolder == nil ? 1 : 0.25)
            if state.openFolder != nil { LauncherFolderView(state: state) }
            if state.renaming != nil { LauncherRename(state: state) }
        }
        .ignoresSafeArea()
        .modifier(LauncherScheme(theme: state.model.document.settings.launcher.appearance.theme))
    }
}

/// Hell, dunkel oder wie macOS.
private struct LauncherScheme: ViewModifier {
    @Environment(\.colorScheme) private var system
    let theme: DockTheme

    func body(content: Content) -> some View {
        let scheme: ColorScheme = switch theme {
        case .dark: .dark
        case .light: .light
        case .system: system
        }
        content.environment(\.colorScheme, scheme)
    }
}

extension LauncherState {
    /// Farbe von Titeln und Beschriftungen.
    var titleColor: Color {
        model.document.settings.launcher.appearance.titleColor.map { Color($0) } ?? .primary
    }
}

private struct LauncherToolbar: View {
    @Bindable var state: LauncherState

    var body: some View {
        HStack(spacing: 12) {
            Picker(selection: $state.viewMode) {
                Text("launcher.view.grid", bundle: .docky).tag(LauncherViewMode.grid)
                Text("launcher.view.categories", bundle: .docky).tag(LauncherViewMode.categories)
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .fixedSize()
            if state.viewMode == .grid {
                Menu {
                    Button { state.sortByName() } label: { Text("launcher.sortByName", bundle: .docky) }
                    Button { state.groupAutomatically() } label: { Text("launcher.autoGroup", bundle: .docky) }
                } label: {
                    Label { Text("launcher.sort", bundle: .docky) } icon: { Image(systemName: "arrow.up.arrow.down") }
                }
                .fixedSize()
                Toggle(isOn: Binding(
                    get: { state.isSelecting },
                    set: { state.isSelecting = $0; if !$0 { state.selection = [] } }
                )) {
                    Text("launcher.select", bundle: .docky)
                }
                .toggleStyle(.button)
                if state.isSelecting {
                    Button { state.groupSelection() } label: { Text("launcher.group", bundle: .docky) }
                        .disabled(state.selection.count < 2)
                    Button { state.hideSelection() } label: { Text("launcher.hide", bundle: .docky) }
                        .disabled(state.selection.isEmpty)
                }
            }
        }
        .controlSize(.large)
    }
}

/// Ein App- oder Ordnersymbol mit Namen.
struct LauncherIcon: View {
    let state: LauncherState
    let item: LauncherItem
    var iconSize: CGFloat = 72

    var body: some View {
        let appearance = state.model.document.settings.launcher.appearance
        VStack(spacing: 6) {
            Group {
                switch item {
                case let .app(path):
                    Image(nsImage: state.icon(path)).resizable().scaledToFit()
                case let .folder(folder):
                    let columns = Array(repeating: GridItem(.fixed(iconSize * 0.24), spacing: iconSize * 0.05), count: 3)
                    LazyVGrid(columns: columns, spacing: iconSize * 0.05) {
                        ForEach(folder.apps.prefix(9), id: \.self) { path in
                            Image(nsImage: state.icon(path)).resizable().scaledToFit()
                        }
                    }
                    .frame(width: iconSize * 0.9, height: iconSize * 0.9)
                    .background(.primary.opacity(0.15), in: RoundedRectangle(cornerRadius: iconSize * 0.22))
                }
            }
            .frame(width: iconSize, height: iconSize)
            .overlay(alignment: .topTrailing) {
                if state.isSelecting {
                    Image(systemName: state.selection.contains(item.id) ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 18))
                        .foregroundStyle(.white, state.selection.contains(item.id) ? Color.accentColor : .clear)
                }
            }
            if appearance.showsLabels {
                Text(verbatim: state.title(item))
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(state.titleColor)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: state.title(item)))
        .accessibilityAddTraits(.isButton)
    }
}

/// Kontextmenü eines Eintrags.
struct LauncherItemMenu: View {
    let state: LauncherState
    let item: LauncherItem
    /// Ordner, in dem der Eintrag liegt.
    var folder: String?

    var body: some View {
        switch item {
        case let .app(path):
            Button { state.open(path) } label: { Text("menu.open", bundle: .docky) }
            Button {
                state.close()
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            } label: { Text("menu.showInFinder", bundle: .docky) }
            Button { state.addToDock(path) } label: { Text("launcher.addToDock", bundle: .docky) }
            Divider()
            Button { state.startRenaming(path, current: state.name(path)) } label: { Text("launcher.rename", bundle: .docky) }
            if let folder {
                Button { state.change { $0.removeFromFolder(folder, app: path) } } label: {
                    Text("launcher.removeFromFolder", bundle: .docky)
                }
            }
            if state.layout.hidden.contains(path) {
                Button { state.change { $0.restore(path) } } label: { Text("launcher.restore", bundle: .docky) }
            } else {
                Button { state.change { $0.hide([path]) } } label: { Text("launcher.hide", bundle: .docky) }
            }
        case let .folder(content):
            Button { state.click(item, command: false) } label: { Text("menu.open", bundle: .docky) }
            Button { state.startRenaming(item.id, current: content.name) } label: { Text("launcher.rename", bundle: .docky) }
            Button { sort() } label: { Text("launcher.sortByName", bundle: .docky) }
            Button { state.change { $0.dissolve(item.id) } } label: { Text("launcher.dissolve", bundle: .docky) }
        }
    }

    private func sort() {
        let names = Dictionary(item.apps.map { ($0, state.name($0)) }, uniquingKeysWith: { a, _ in a })
        state.change { $0.sortFolder(item.id) { names[$0] ?? $0 } }
    }
}

private struct LauncherGrid: View {
    let state: LauncherState
    private var iconSize: CGFloat { state.model.document.settings.launcher.appearance.iconSize }
    private var cell: CGSize { CGSize(width: iconSize + 68, height: iconSize + 52) }

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { proxy in
                let columns = max(3, min(9, Int((proxy.size.width - 160) / cell.width)))
                let rows = max(2, min(6, Int(proxy.size.height / cell.height)))
                let pages = LauncherLayout.pages(state.items, size: columns * rows)
                let page = min(state.page, pages.count - 1)
                HStack(spacing: 0) {
                    edge(-1, visible: page > 0)
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(cell.width), spacing: 0), count: columns),
                        spacing: 0
                    ) {
                        ForEach(pages[page]) { item in tile(item) }
                    }
                    .frame(width: CGFloat(columns) * cell.width)
                    .frame(maxHeight: .infinity, alignment: .top)
                    edge(1, visible: page < pages.count - 1)
                }
                .frame(maxWidth: .infinity)
                .onAppear { state.pageSize = columns * rows }
                .onChange(of: columns * rows) { _, size in state.pageSize = size }
            }
            dots
        }
    }

    private func tile(_ item: LauncherItem) -> some View {
        LauncherIcon(state: state, item: item, iconSize: iconSize)
            .frame(width: cell.width, height: cell.height)
            .background {
                if state.dropTarget == item.id {
                    RoundedRectangle(cornerRadius: 18).fill(.primary.opacity(0.14))
                }
            }
            .onTapGesture { state.click(item, command: NSEvent.modifierFlags.contains(.command)) }
            .draggable(item.id) { LauncherIcon(state: state, item: item).frame(width: cell.width) }
            .dropDestination(for: String.self) { ids, location in
                guard let id = ids.first else { return false }
                return state.drop(id, on: item.id, position: location.x / cell.width)
            } isTargeted: { inside in
                if inside { state.dropTarget = item.id } else if state.dropTarget == item.id { state.dropTarget = nil }
            }
            .contextMenu { LauncherItemMenu(state: state, item: item) }
    }

    /// Seitenpfeil; beim Ziehen darüber blättert er.
    private func edge(_ offset: Int, visible: Bool) -> some View {
        Button { state.turnPage(by: offset) } label: {
            Image(systemName: offset < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 26, weight: .semibold))
                .frame(width: 64)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(visible ? 0.7 : 0.05)
        .dropDestination(for: String.self) { ids, _ in
            // Auf den Pfeil gelegt: ans Ende der Nachbarseite.
            guard let id = ids.first else { return false }
            let pages = LauncherLayout.pages(state.items, size: state.pageSize)
            let target = min(max(state.page + offset, 0), pages.count - 1)
            guard let anchor = (offset < 0 ? pages[target].last : pages[target].first) else { return false }
            state.change { $0.move([id], next: anchor.id, after: offset < 0) }
            state.page = target
            return true
        } isTargeted: { inside in
            if inside { state.turnPage(by: offset) }
        }
    }

    private var dots: some View {
        let count = LauncherLayout.pages(state.items, size: state.pageSize).count
        return HStack(spacing: 10) {
            if count > 1 {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(.primary.opacity(index == min(state.page, count - 1) ? 0.95 : 0.3))
                        .frame(width: 8, height: 8)
                        .contentShape(Rectangle().inset(by: -5))
                        .onTapGesture { state.page = index }
                }
            }
        }
        .frame(height: 10)
    }
}

private struct LauncherCategories: View {
    let state: LauncherState

    var body: some View {
        let hidden = Set(state.layout.hidden)
        let shown = state.apps.filter { !hidden.contains($0.path) }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                section(
                    String(localized: "category.recent", bundle: .docky),
                    state.layout.recent(state.apps, system: state.systemDates)
                )
                ForEach(AppCategory.allCases, id: \.self) { category in
                    section(LauncherState.title(category), shown.filter { $0.category == category })
                }
                section(
                    String(localized: "category.hidden", bundle: .docky),
                    state.apps.filter { hidden.contains($0.path) }
                )
            }
            .padding(.horizontal, 60)
            .frame(maxWidth: 1200)
        }
    }

    @ViewBuilder private func section(_ title: String, _ apps: [InstalledApp]) -> some View {
        if !apps.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: title).font(.title3.bold()).foregroundStyle(state.titleColor)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 4)], spacing: 12) {
                    ForEach(apps) { app in
                        LauncherIcon(state: state, item: .app(app.path), iconSize: 56)
                            .onTapGesture { state.open(app.path) }
                            .contextMenu { LauncherItemMenu(state: state, item: .app(app.path)) }
                    }
                }
                .padding(12)
                .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
}

private struct LauncherFolderView: View {
    @Bindable var state: LauncherState

    var body: some View {
        if let id = state.openFolder, case let .folder(folder) = state.items.first(where: { $0.id == id }) {
            let settings = state.model.document.settings.launcher
            let columns = settings.folderColumns
            let pages = LauncherLayout.pages(folder.apps, size: columns * settings.folderRows)
            let page = min(state.folderPage, pages.count - 1)
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { state.cancel() }
                    // Aus dem Ordner herausgezogen.
                    .dropDestination(for: String.self) { paths, _ in
                        guard let path = paths.first else { return false }
                        state.change { $0.removeFromFolder(id, app: path) }
                        return true
                    }
                VStack(spacing: 14) {
                    HStack {
                        Text(verbatim: folder.name).font(.title.bold())
                        Button { state.startRenaming(id, current: folder.name) } label: { Image(systemName: "pencil") }
                        Button {
                            let names = Dictionary(folder.apps.map { ($0, state.name($0)) }, uniquingKeysWith: { a, _ in a })
                            state.change { $0.sortFolder(id) { names[$0] ?? $0 } }
                        } label: {
                            Text("launcher.sortByName", bundle: .docky)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(116), spacing: 0), count: columns), spacing: 12) {
                        ForEach(pages[page], id: \.self) { path in
                            LauncherIcon(state: state, item: .app(path), iconSize: 64)
                                .onTapGesture { state.open(path) }
                                .draggable(path)
                                .dropDestination(for: String.self) { paths, location in
                                    guard let dragged = paths.first else { return false }
                                    state.change { $0.moveInFolder(id, app: dragged, next: path, after: location.x > 58) }
                                    return true
                                }
                                .contextMenu { LauncherItemMenu(state: state, item: .app(path), folder: id) }
                        }
                    }
                    .frame(height: CGFloat(settings.folderRows) * 106, alignment: .top)
                    HStack(spacing: 10) {
                        if pages.count > 1 {
                            ForEach(0..<pages.count, id: \.self) { index in
                                Circle().fill(.primary.opacity(index == page ? 0.95 : 0.3))
                                    .frame(width: 8, height: 8)
                                    .contentShape(Rectangle().inset(by: -5))
                                    .onTapGesture { state.folderPage = index }
                            }
                        }
                    }
                    .frame(height: 10)
                }
                .padding(28)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            }
        }
    }
}

private struct LauncherRename: View {
    @Bindable var state: LauncherState
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).onTapGesture { state.cancel() }
            VStack(alignment: .leading, spacing: 12) {
                Text("launcher.rename.title", bundle: .docky).font(.headline)
                TextField(text: $state.renameText) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { state.finishRenaming() }
                Text("launcher.rename.hint", bundle: .docky).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button { state.cancel() } label: { Text("common.cancel", bundle: .docky) }
                    Button { state.finishRenaming() } label: { Text("launcher.rename", bundle: .docky) }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .frame(width: 340)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
        .onAppear { focused = true }
    }
}
