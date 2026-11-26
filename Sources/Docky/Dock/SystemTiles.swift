import AppKit
import DockyCore
import Observation
import QuickLookThumbnailing

/// Was die Kacheln der Systemelemente zeigen. Aktualisiert wird nur bei sichtbarem Dock.
@MainActor @Observable
final class SystemTiles {
    /// Vorschaubilder der neuesten Downloads, das neueste zuerst.
    private(set) var downloads: [NSImage] = []
    private(set) var trashIsFull = false

    @ObservationIgnored private var downloadURLs: [URL] = []
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Nur abfragen, was im Dock liegt: Der Zugriff auf Downloads fragt nach einer Berechtigung.
    func refresh(downloads wantsDownloads: Bool, trash wantsTrash: Bool) {
        guard task == nil, wantsDownloads || wantsTrash else { return }
        let folder = SystemActions.downloadsURL
        let trash = SystemActions.trash
        task = Task { [weak self] in
            defer { self?.task = nil }
            if wantsTrash {
                let full = await Task.detached { (try? trash.entries().isEmpty == false) ?? false }.value
                self?.trashIsFull = full
            }
            if wantsDownloads {
                let newest = await Task.detached {
                    (try? DownloadsListing.load(folder, limit: 3).files) ?? []
                }.value
                guard let self, newest != downloadURLs else { return }
                var images: [NSImage] = []
                for url in newest { images.append(await Self.thumbnail(for: url)) }
                downloadURLs = newest
                downloads = images
            }
        }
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
