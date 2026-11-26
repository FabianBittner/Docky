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

    /// Normales Beenden: Die App darf nach ungesicherten Änderungen fragen.
    static func quit(bundleID: String, path: String) {
        for app in RunningAppsMonitor.instances(bundleID: bundleID, path: path) {
            app.terminate()
        }
    }

    /// Fragt nach Apps und heftet sie vor dem Eintrag an `index` an, sonst am Ende.
    static func chooseApps(for model: AppModel, at index: Int? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.prompt = String(localized: "panel.add", bundle: .docky)
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        model.document.addApps(
            panel.urls.compactMap(DockItem.app(at:)), at: index ?? model.document.items.count
        )
    }

    static func chooseIcon(for id: DockItem.ID, model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = String(localized: "panel.choose", bundle: .docky)
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard NSImage(contentsOf: url) != nil else { throw CocoaError(.fileReadCorruptFile) }
            let name = try model.icons.add(copyOf: url)
            guard let index = model.document.items.firstIndex(where: { $0.id == id }) else { return }
            model.document.items[index].customIcon = name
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
