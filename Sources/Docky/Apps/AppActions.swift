import AppKit
import DockyCore
import UniformTypeIdentifiers

/// Alles, was Docky mit Apps anstellt.
@MainActor
enum AppActions {
    static let finderBundleID = "com.apple.finder"

    /// Wo die App liegt, auch wenn sie seit dem Anheften verschoben wurde.
    static func url(bundleID: String, path: String) -> URL? {
        if FileManager.default.fileExists(atPath: path) { return URL(filePath: path) }
        return bundleID.isEmpty
            ? nil
            : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    }

    /// Name wie im Finder, aber nie mit „.app“, auch wenn dort alle Endungen sichtbar sind.
    static func name(path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Startet die App oder holt sie nach vorn.
    static func open(bundleID: String, path: String, files: [URL] = []) {
        guard let url = url(bundleID: bundleID, path: path) else {
            showError("error.appMissing", detail: path)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        let completion: @Sendable (NSRunningApplication?, (any Error)?) -> Void = { _, error in
            guard let error else { return }
            let detail = error.localizedDescription
            Task { @MainActor in showError("error.openFailed", detail: detail) }
        }
        if files.isEmpty {
            NSWorkspace.shared.openApplication(
                at: url, configuration: configuration, completionHandler: completion
            )
        } else {
            NSWorkspace.shared.open(
                files, withApplicationAt: url, configuration: configuration,
                completionHandler: completion
            )
        }
    }

    static func showInFinder(bundleID: String, path: String) {
        guard let url = url(bundleID: bundleID, path: path) else {
            showError("error.appMissing", detail: path)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Das selbst gewählte Symbol, sonst das der App.
    static func icon(for item: DockItem, icons: IconStore) -> NSImage {
        if let image = BackgroundImages.image(item.customIcon, in: icons) { return image }
        if case let .folder(path) = item.kind { return NSWorkspace.shared.icon(forFile: path) }
        if case let .file(path) = item.kind { return NSWorkspace.shared.icon(forFile: path) }
        guard case let .app(bundleID, path) = item.kind,
              let url = url(bundleID: bundleID, path: path)
        else {
            return NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil)
                ?? NSImage()
        }
        return NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
    }

    static func openFile(_ url: URL) {
        if !NSWorkspace.shared.open(url) {
            showError("error.openFailed", detail: url.path(percentEncoded: false))
        }
    }

    static func copy(file: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([file as NSURL])
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// In den Papierkorb, von dort lässt sich die Datei zurückholen.
    static func moveToTrash(_ url: URL) {
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } catch {
            showError("error.trashFailed", detail: error.localizedDescription)
        }
    }

    static func openFilePrivacySettings() {
        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"
        if let url = URL(string: address) { NSWorkspace.shared.open(url) }
    }

    /// Fragt nach Ordnern und heftet sie vor dem Eintrag an `index` an.
    static func chooseFolders(for model: AppModel, bar: DockBar.ID, at index: Int) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "panel.add", bundle: .docky)
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let folders = panel.urls.compactMap(DockItem.folder(at:))
        model.document.updateBar(id: bar) { $0.insert(folders, at: index) }
    }

    /// Fragt nach Apps für einen App-Ordner.
    static func chooseApps(forFolder folderID: DockItem.ID, bar: DockBar.ID, model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.prompt = String(localized: "panel.add", bundle: .docky)
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let apps = panel.urls.compactMap(DockItem.app(at:))
        model.document.updateBar(id: bar) { $0.merge(apps, into: folderID, folderName: "") }
    }

    static func renameFolder(_ folderID: DockItem.ID, bar: DockBar.ID, name: String, model: AppModel) {
        let field = NSTextField(string: name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        let alert = NSAlert()
        alert.messageText = String(localized: "folder.rename.title", bundle: .docky)
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "folder.rename.confirm", bundle: .docky))
        alert.addButton(withTitle: String(localized: "button.cancel", bundle: .docky))
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue
        model.document.updateBar(id: bar) { $0.renameFolder(folderID, to: name) }
    }

    static var newFolderName: String {
        String(localized: "folder.defaultName", bundle: .docky)
    }

    /// Normales Beenden: Die App darf nach ungesicherten Änderungen fragen.
    static func quit(bundleID: String, path: String) {
        for app in RunningAppsMonitor.instances(bundleID: bundleID, path: path) {
            app.terminate()
        }
    }

    /// Fragt nach Apps und heftet sie vor dem Eintrag an `index` an, sonst am Ende.
    /// Ohne `bar` in die Hauptleiste.
    static func chooseApps(for model: AppModel, bar: DockBar.ID? = nil, at index: Int? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.prompt = String(localized: "panel.add", bundle: .docky)
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        let apps = panel.urls.compactMap(DockItem.app(at:))
        model.document.updateBar(id: bar ?? model.document.primaryBar.id) {
            $0.addApps(apps, at: index ?? $0.items.count)
        }
    }

    static func chooseIcon(for id: DockItem.ID, bar: DockBar.ID, model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = String(localized: "panel.choose", bundle: .docky)
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard NSImage(contentsOf: url) != nil else { throw CocoaError(.fileReadCorruptFile) }
            let name = try model.icons.add(copyOf: url)
            model.document.updateItem(id, in: bar) { $0.customIcon = name }
        } catch {
            showError("error.iconFailed", detail: error.localizedDescription)
        }
    }

    private static func showError(_ key: String.LocalizationValue, detail: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: key, bundle: .docky)
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
