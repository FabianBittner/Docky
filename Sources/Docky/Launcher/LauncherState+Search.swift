import AppKit
import DockyCore

extension LauncherState {
    var isShowingResults: Bool { searchMode != .apps || !query.isEmpty }

    var columns: Int {
        switch searchMode {
        case .apps: query.isEmpty || calculation == nil ? 7 : 1
        case .emoji: 12
        case .files, .clipboard: 1
        }
    }

    var calculation: String? {
        Calculator.evaluate(query).map { Calculator.format($0) }
    }

    var results: [LauncherResult] {
        switch searchMode {
        case .apps:
            // Eine Rechnung ersetzt die App-Treffer.
            if let calculation { return [.calculation(calculation)] }
            let hidden = Set(layout.hidden)
            return TextMatch.rank(apps.filter { !hidden.contains($0.path) }, query: query, limit: 42) {
                layout.name(of: $0)
            }.map(LauncherResult.app)
        case .files:
            return files.results.map(LauncherResult.file)
        case .clipboard:
            return model.widgets.clipboard.history.filtered(.recent, query: query).prefix(60).map(LauncherResult.clip)
        case .emoji:
            if !query.isEmpty { return EmojiCatalog.search(query).map(LauncherResult.emoji) }
            let all = EmojiCatalog.all
            let chosen: [Emoji] = switch emojiSection {
            case .favorites: layout.favoriteEmoji.compactMap { c in all.first { $0.character == c } }
            case .recent: layout.recentEmoji.compactMap { c in all.first { $0.character == c } }
            case let .category(category): all.filter { $0.category == category }
            }
            return chosen.map(LauncherResult.emoji)
        }
    }

    func queryChanged() {
        highlight = 0
        if searchMode == .files { files.search(query) } else { files.stop() }
    }

    func activate(_ result: LauncherResult) {
        switch result {
        case let .calculation(text): copyText(text)
        case let .app(app): open(app.path)
        case let .file(url):
            close()
            NSWorkspace.shared.open(url)
        case let .clip(entry):
            model.widgets.clipboard.copy(entry)
            close()
        case let .emoji(emoji):
            change { $0.useEmoji(emoji.character) }
            copyText(emoji.character)
        }
    }

    var highlighted: LauncherResult? {
        let results = results
        return results.indices.contains(highlight) ? results[highlight] : nil
    }

    /// Tasten, solange Ergebnisse zu sehen sind. `false` überlässt sie dem Suchfeld.
    func handleSearchKey(_ keyCode: UInt16, command: Bool, shift: Bool) -> Bool {
        if keyCode == 48 {
            searchMode = searchMode.next(backwards: shift)
            return true
        }
        guard isShowingResults else { return false }
        let direction: GridNavigation.Direction? = switch keyCode {
        case 123 where columns > 1: .left
        case 124 where columns > 1: .right
        case 125: .down
        case 126: .up
        default: nil
        }
        if let direction {
            highlight = GridNavigation.move(highlight, direction, columns: columns, count: results.count)
            return true
        }
        guard let result = highlighted else { return false }
        switch (keyCode, result) {
        case (36, let .file(url)) where command, (76, let .file(url)) where command: reveal(url)
        case (36, _), (76, _): activate(result)
        case (16, let .file(url)) where command: preview(url)
        case (51, let .file(url)) where command: confirmTrash(url)
        default: return false
        }
        return true
    }

    // MARK: - Dateiaktionen

    func reveal(_ url: URL) {
        close()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func preview(_ url: URL) { showPreview(url) }

    func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        close()
    }

    func copyFile(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([url as NSURL])
        close()
    }

    func addFileToDock(_ url: URL) {
        var isDirectory: ObjCBool = false
        let path = url.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return }
        let item = DockItem.app(at: url)
            ?? DockItem(kind: isDirectory.boolValue ? .folder(path: path) : .file(path: path))
        model.document.insert([item], at: model.document.items.count)
    }

    func confirmTrash(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = String(localized: "search.trash.title \(url.lastPathComponent)", bundle: .docky)
        alert.informativeText = String(localized: "search.trash.detail", bundle: .docky)
        let confirm = alert.addButton(withTitle: String(localized: "search.trash", bundle: .docky))
        confirm.hasDestructiveAction = true
        confirm.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "common.cancel", bundle: .docky)).keyEquivalent = "\r"
        // Über dem Launcher.
        alert.window.level = .popUpMenu
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        NSWorkspace.shared.recycle([url]) { [weak self] _, error in
            DispatchQueue.main.async {
                if error == nil { self?.files.remove(url) } else { NSSound.beep() }
            }
        }
    }
}
