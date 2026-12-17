import Foundation
import Observation

/// Dateisuche über den Spotlight-Index.
@MainActor @Observable
final class FileSearch {
    private(set) var results: [URL] = []
    private(set) var isSearching = false

    @ObservationIgnored private let query = NSMetadataQuery()
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var pending: Task<Void, Never>?

    func search(_ text: String) {
        pending?.cancel()
        query.stop()
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count > 1 else {
            results = []
            isSearching = false
            return
        }
        isSearching = true
        // Nicht bei jedem Tastendruck suchen.
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.start(text)
        }
    }

    func stop() {
        pending?.cancel()
        query.stop()
        results = []
        isSearching = false
    }

    func remove(_ url: URL) {
        results.removeAll { $0 == url }
    }

    private func start(_ text: String) {
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.finish() }
            }
        }
        query.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, text)
        query.searchScopes = [NSMetadataQueryUserHomeScope, NSMetadataQueryLocalComputerScope]
        query.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        query.start()
    }

    private func finish() {
        query.disableUpdates()
        var found: [URL] = []
        for index in 0..<query.resultCount where found.count < 60 {
            guard let item = query.result(at: index) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  // Eingeweide von Systemordnern und Bibliotheken interessieren niemanden.
                  !path.contains("/Library/"), !path.hasPrefix("/System/")
            else { continue }
            found.append(URL(filePath: path))
        }
        query.stop()
        // Sonst meldet schon die nächste Suche kein Ergebnis mehr.
        query.enableUpdates()
        results = found
        isSearching = false
    }
}
