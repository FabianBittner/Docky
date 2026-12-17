import DockyCore
import Foundation
import Observation

/// Die GIF-Suche im Bearbeiten-Fenster. Der Schlüssel liegt nur im Schlüsselbund und wird nur
/// auf einen Klick des Benutzers gelesen; kein `@State`, siehe CLAUDE.md.
@MainActor @Observable
final class GifSearch {
    enum Message: Equatable {
        case needsKey, invalidKey, rateLimited, unavailable, noResults, saveFailed
        case problem(GIFLimits.Violation)
    }

    var query = ""
    var keyInput = ""
    private(set) var results: [GiphyResult] = []
    private(set) var message: Message?
    private(set) var isBusy = false
    private(set) var hasKey: Bool?
    private(set) var downloading: String?
    @ObservationIgnored private var key: String?
    @ObservationIgnored private let store: any TokenStore
    @ObservationIgnored private var task: Task<Void, Never>?

    init(store: any TokenStore = KeychainTokenStore(
        service: "local.docky.Docky.giphy", label: "Docky GIF-Suche Schlüssel"
    )) {
        self.store = store
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration, delegate: GiphyRedirectGuard(), delegateQueue: nil)
    }()

    func saveKey() {
        guard let new = GiphyAPI.normalizedKey(keyInput) else {
            message = .invalidKey
            return
        }
        // Der Schlüssel bleibt nicht im Feld stehen.
        keyInput = ""
        do {
            try store.save(new)
            key = new
            hasKey = true
            message = nil
        } catch {
            message = .saveFailed
        }
    }

    func deleteKey() {
        try? store.delete()
        key = nil
        hasKey = false
        results = []
        message = .needsKey
    }

    /// Liest den Schlüssel, falls nötig; ruft nur ein Klick auf.
    private func resolveKey() -> String? {
        if let key { return key }
        if case let .token(stored) = store.read(allowsInteraction: true) {
            key = stored
            hasKey = true
            return stored
        }
        hasKey = false
        message = .needsKey
        return nil
    }

    func search() {
        guard let key = resolveKey() else { return }
        task?.cancel()
        message = nil
        isBusy = true
        let term = query
        task = Task { [weak self] in
            do {
                guard let request = GiphyAPI.searchRequest(query: term, key: key) else { throw GiphyError.unavailable }
                let (data, response) = try await Self.session.data(for: request)
                guard let status = (response as? HTTPURLResponse)?.statusCode else { throw GiphyError.unavailable }
                if let error = GiphyAPI.error(forStatus: status) { throw error }
                let found = try GiphyAPI.parse(data)
                guard !Task.isCancelled else { return }
                self?.results = found
                self?.message = found.isEmpty ? .noResults : nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.results = []
                self?.message = switch error as? GiphyError {
                case .invalidKey: .invalidKey
                case .rateLimited: .rateLimited
                default: .unavailable
                }
            }
            self?.isBusy = false
        }
    }

    /// Lädt das GIF, prüft es und legt es in den GIF-Ordner; liefert den Dateinamen.
    func choose(_ result: GiphyResult, into store: IconStore) async -> String? {
        guard downloading == nil, let request = GiphyAPI.imageRequest(result.download) else { return nil }
        downloading = result.id
        message = nil
        defer { downloading = nil }
        let temporary = FileManager.default.temporaryDirectory
            .appending(path: "docky-gif-\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            let (data, response) = try await Self.session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw GiphyError.unavailable }
            guard data.count <= GIFLimits.maxBytes else {
                message = .problem(.fileTooLarge)
                return nil
            }
            try data.write(to: temporary)
            if let violation = GIFLibrary.check(temporary) {
                message = .problem(violation)
                return nil
            }
            return try store.add(copyOf: temporary)
        } catch {
            message = .unavailable
            return nil
        }
    }

    func text(_ message: Message) -> String {
        let key = switch message {
        case .needsKey: "gifsearch.needsKey"
        case .invalidKey: "gifsearch.invalidKey"
        case .rateLimited: "gifsearch.rateLimited"
        case .unavailable: "gifsearch.unavailable"
        case .noResults: "gifsearch.noResults"
        case .saveFailed: "gifsearch.saveFailed"
        case let .problem(violation): "gif.problem.\(violation)"
        }
        return Bundle.docky.localizedString(forKey: key, value: nil, table: nil)
    }
}

/// Folgt Weiterleitungen nur innerhalb von Giphy.
private final class GiphyRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url.map(GiphyAPI.isAllowed) == true ? request : nil)
    }
}
