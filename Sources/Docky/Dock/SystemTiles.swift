import AppKit
import DockyCore
import Observation
import QuickLookThumbnailing

/// Was die Kacheln der Systemelemente zeigen, einmal für alle Leisten. Aktualisiert wird nur, was
/// eine sichtbare Leiste zeigt.
@MainActor @Observable
final class SystemTiles {
    /// Vorschaubilder der neuesten Downloads, das neueste zuerst.
    private(set) var downloads: [NSImage] = []
    private(set) var trashIsFull = false

    private struct Wish {
        var downloads = false
        var trash = false
    }

    /// Je sichtbarer Leiste.
    @ObservationIgnored private var wishes: [UUID: Wish] = [:]
    @ObservationIgnored private var loading = Wish()
    /// Während des Ladens kam ein Wunsch hinzu, den der laufende Durchgang nicht erfüllt.
    @ObservationIgnored private var isOutdated = false
    @ObservationIgnored private var downloadURLs: [URL] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    private var wanted: Wish {
        Wish(downloads: wishes.values.contains(where: \.downloads), trash: wishes.values.contains(where: \.trash))
    }

    /// Nur melden, was in der Leiste liegt: Der Zugriff auf Downloads fragt nach einer Berechtigung.
    func refresh(for bar: UUID, downloads: Bool, trash: Bool) {
        wishes[bar] = Wish(downloads: downloads, trash: trash)
        refresh()
    }

    /// Die Leiste ist verschwunden.
    func remove(_ bar: UUID) {
        wishes[bar] = nil
    }

    func refresh() {
        let wanted = wanted
        guard wanted.downloads || wanted.trash else { return }
        guard task == nil else {
            if wanted.downloads && !loading.downloads || wanted.trash && !loading.trash { isOutdated = true }
            return
        }
        loading = wanted
        let folder = SystemActions.downloadsURL
        let trash = SystemActions.trash
        task = Task { [weak self] in
            if wanted.trash {
                let full = await Task.detached { (try? trash.entries().isEmpty == false) ?? false }.value
                self?.trashIsFull = full
            }
            // Inzwischen kann die letzte Leiste mit Downloads verschwunden sein.
            if wanted.downloads, self?.wanted.downloads == true { await self?.loadDownloads(folder) }
            self?.finished()
        }
    }

    private func finished() {
        task = nil
        guard isOutdated else { return }
        isOutdated = false
        refresh()
    }

    private func loadDownloads(_ folder: URL) async {
        let newest = await Task.detached {
            (try? DownloadsListing.load(folder, limit: 3).files) ?? []
        }.value
        guard newest != downloadURLs else { return }
        var images: [NSImage] = []
        for url in newest { images.append(await Self.thumbnail(for: url)) }
        downloadURLs = newest
        downloads = images
    }

    private static func thumbnail(for url: URL) async -> NSImage {
        let request = QLThumbnailGenerator.Request(
            fileAt: url, size: CGSize(width: 96, height: 96), scale: 2,
            representationTypes: .thumbnail
        )
        let image: CGImage? = await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { result, _ in
                continuation.resume(returning: result?.cgImage)
            }
        }
        return image.map { NSImage(cgImage: $0, size: .zero) }
            ?? NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
    }
}
