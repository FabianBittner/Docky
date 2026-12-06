import DockyCore
import Foundation
import Observation

/// Holt Abfahrten und merkt sie sich, damit auch ohne Netz etwas zu sehen ist.
@MainActor @Observable
final class TransitService {
    /// Je `cacheKey` einer Haltestelle.
    private(set) var boards: [String: TransitBoard] = [:]
    /// Haltestellen, deren letzter Abruf gescheitert ist.
    private(set) var failed: Set<String> = []

    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private let provider: any TransitProvider
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private var retryAfter: [String: Date] = [:]

    init(cacheURL: URL, provider: any TransitProvider = VBBTransportRest(fetch: TransitSession.fetch)) {
        self.cacheURL = cacheURL
        self.provider = provider
        // Nur ein Zwischenspeicher: Unlesbares wird beim nächsten Abruf ersetzt.
        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode([String: TransitBoard].self, from: data) {
            boards = cached
        }
    }

    func board(for stop: TransitStop) -> TransitBoard? { boards[stop.cacheKey] }

    /// Darf beliebig oft aufgerufen werden: gefragt wird je Haltestelle höchstens einmal je
    /// `TransitBoard.lifetime`, nach Fehlern erst ab `retryAfter`.
    func refresh(_ stops: [TransitStop]) {
        let now = Date()
        for stop in stops {
            let key = stop.cacheKey
            guard TransitSchedule.shouldFetch(
                isRunning: running.contains(key), board: boards[key], retryAfter: retryAfter[key], now: now
            ) else { continue }
            running.insert(key)
            Task { await load(stop, now: now) }
        }
    }

    func search(_ query: String) async throws -> [TransitStop] {
        try await provider.searchStops(query)
    }

    private func load(_ stop: TransitStop, now: Date) async {
        let key = stop.cacheKey
        defer { running.remove(key) }
        do {
            boards[key] = try await provider.departures(stop: stop, now: now)
            failed.remove(key)
            retryAfter[key] = nil
            save()
        } catch {
            failed.insert(key)
            retryAfter[key] = Date() + TransitSchedule.delay(after: error)
        }
    }

    private func save() {
        let recent = TransitBoard.cacheable(boards, now: Date())
        guard let data = try? JSONEncoder().encode(recent) else { return }
        try? FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: cacheURL, options: .atomic)
    }
}

/// Die Netzanfragen: ohne Cookies und ohne Angaben zur Person.
private enum TransitSession {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "TransitWidget/1.0"]
        return URLSession(configuration: configuration)
    }()

    static let fetch: VBBTransportRest.Fetch = { url, timeout in
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response.statusCode)
    }
}
