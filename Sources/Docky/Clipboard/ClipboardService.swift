import AppKit
import CryptoKit
import DockyCore
import Observation
import os

/// Beobachtet die Zwischenablage, solange der Verlauf eingeschaltet ist, und hält ihn.
/// Alles bleibt auf diesem Mac.
@MainActor @Observable
final class ClipboardService {
    private(set) var history: ClipHistory
    /// macOS erlaubt Docky das Mitlesen nicht oder fragt jedes Mal.
    private(set) var accessProblem: AccessProblem?

    enum AccessProblem { case denied, asks }

    @ObservationIgnored let store: ClipboardStore
    @ObservationIgnored private var settings = ClipboardSettings()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var changeCount = 0
    /// Die zuletzt aktive App, falls inzwischen gewechselt wurde.
    @ObservationIgnored private var previousApp: String?
    @ObservationIgnored private let logger = Logger(subsystem: "local.docky.Docky", category: "clipboard")

    /// Zum Ausprobieren austauschbar, sonst die allgemeine Zwischenablage.
    @ObservationIgnored private let pasteboard: NSPasteboard

    init(directory: URL, pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
        store = ClipboardStore(directory: directory)
        history = store.load()
    }

    func apply(_ settings: ClipboardSettings) {
        let limitChanged = settings.limit != self.settings.limit
        self.settings = settings
        if limitChanged { change { $0.prune(limit: settings.limit) } }
        refreshAccess()
        guard settings.isEnabled != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard settings.isEnabled else { return }
        // Was schon auf der Zwischenablage liegt, wurde vor dem Einschalten kopiert.
        changeCount = pasteboard.changeCount
        previousApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refreshAccess() {
        var problem: AccessProblem?
        if #available(macOS 15.4, *) {
            switch pasteboard.accessBehavior {
            case .alwaysDeny: problem = .denied
            case .ask: problem = .asks
            default: break
            }
        }
        if problem != accessProblem { accessProblem = problem }
    }

    private func poll() {
        let app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        defer { previousApp = app }
        guard pasteboard.changeCount != changeCount else { return }
        changeCount = pasteboard.changeCount
        refreshAccess()
        guard accessProblem != .denied else { return }

        let types = pasteboard.types?.map(\.rawValue) ?? []
        let source = pasteboard.string(forType: .init("org.nspasteboard.source"))
        // Im Zweifel verwerfen: Auch die App von eben kann noch die Quelle sein.
        guard ClipRules.allows(
            types: types, apps: [app, previousApp, source].compactMap { $0 },
            excluded: settings.excludedApps
        ), let entry = read() else { return }
        change { $0.add(entry, limit: settings.limit) }
    }

    private func read() -> ClipEntry? {
        let files = (pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []).map { $0.path(percentEncoded: false) }
        if !files.isEmpty {
            return ClipEntry(kind: .files, files: files, fingerprint: "files:" + files.joined(separator: "\n"))
        }
        // Kopierte Bilder bringen oft auch ihre Adresse als Text mit; das Bild zählt.
        if let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) {
            let text = pasteboard.string(forType: .string)
            if text == nil || ClipRules.kind(of: text ?? "") == .link { return image(data) }
        }
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= ClipRules.maxTextBytes
        else { return nil }
        return ClipEntry(kind: ClipRules.kind(of: text), text: text, fingerprint: "text:" + text)
    }

    private func image(_ data: Data) -> ClipEntry? {
        guard data.count <= ClipRules.maxImageBytes,
              let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
        else { return nil }
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        let fingerprint = "image:" + hash
        // Dasselbe Bild nicht doppelt ablegen.
        let existing = history.entries.first { $0.fingerprint == fingerprint }?.imageName
        guard let name = existing ?? (try? store.addImage(png)) else { return nil }
        return ClipEntry(kind: .image, imageName: name, fingerprint: fingerprint)
    }

    // MARK: - Aktionen

    func copy(_ entry: ClipEntry) {
        pasteboard.clearContents()
        switch entry.kind {
        case .text, .link, .color:
            pasteboard.setString(entry.text, forType: .string)
        case .files:
            pasteboard.writeObjects(entry.files.map { URL(filePath: $0) as NSURL })
        case .image:
            if let url = entry.imageName.flatMap(store.imageURL), let data = try? Data(contentsOf: url) {
                pasteboard.setData(data, forType: .png)
            }
        }
        // Das eigene Kopieren nicht erneut aufnehmen, den Eintrag aber nach oben holen.
        changeCount = pasteboard.changeCount
        var entry = entry
        entry.date = Date()
        change { $0.add(entry, limit: settings.limit) }
    }

    func remove(_ id: ClipEntry.ID) {
        change { $0.remove(id) }
    }

    func toggleFavorite(_ id: ClipEntry.ID) {
        change {
            $0.toggleFavorite(id)
            return $0.prune(limit: settings.limit)
        }
    }

    func confirmRemoveAll() {
        guard !history.entries.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "clipboard.clear.title", bundle: .docky)
        alert.informativeText = String(localized: "clipboard.clear.detail", bundle: .docky)
        let confirm = alert.addButton(withTitle: String(localized: "clipboard.clear.confirm", bundle: .docky))
        confirm.hasDestructiveAction = true
        confirm.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "button.cancel", bundle: .docky)).keyEquivalent = "\r"
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        change { $0.removeAll() }
    }

    /// Ändert den Verlauf, sichert ihn und entfernt dann die nicht mehr benötigten Bilder.
    /// `body` liefert die herausgefallenen Einträge.
    private func change(_ body: (inout ClipHistory) -> [ClipEntry]) {
        var next = history
        let removed = body(&next)
        guard next != history else { return }
        history = next
        do {
            try store.save(next)
            let used = Set(next.entries.compactMap(\.imageName))
            store.discardImages(of: removed.filter { $0.imageName.map { !used.contains($0) } == true })
        } catch {
            logger.error("Verlauf nicht gespeichert: \(String(describing: error), privacy: .public)")
        }
    }
}
