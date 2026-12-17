import DockyCore
import Foundation
import Observation

/// Holt Wetter von Open-Meteo und merkt es sich, damit auch ohne Netz etwas zu sehen ist.
@MainActor @Observable
final class WeatherService {
    private(set) var reports: [String: WeatherReport] = [:]
    /// Orte, deren letzter Abruf gescheitert ist.
    private(set) var failed: Set<String> = []

    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private var retryAfter: [String: Date] = [:]
    @ObservationIgnored private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    init(cacheURL: URL) {
        self.cacheURL = cacheURL
        // Nur ein Zwischenspeicher: Unlesbares wird beim nächsten Abruf ersetzt.
        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode([String: WeatherReport].self, from: data) {
            reports = cached
        }
    }

    func report(for place: WeatherPlace) -> WeatherReport? { reports[place.cacheKey] }

    func refresh(_ places: [WeatherPlace]) {
        let now = Date()
        for place in Set(places) {
            let key = place.cacheKey
            guard !running.contains(key),
                  reports[key]?.needsRefresh(now: now) != false,
                  // Weiter weg als eine Minute liegt der Termin nur, wenn die Uhr zurückgestellt wurde.
                  retryAfter[key].map({ now >= $0 || $0.timeIntervalSince(now) > 60 }) != false
            else { continue }
            running.insert(key)
            Task { await fetch(place) }
        }
    }

    private func fetch(_ place: WeatherPlace) async {
        let key = place.cacheKey
        defer { running.remove(key) }
        do {
            let data = try await load(OpenMeteo.forecastURL(place))
            reports[key] = try OpenMeteo.report(from: data, fetched: Date())
            failed.remove(key)
            retryAfter[key] = nil
            save()
        } catch {
            failed.insert(key)
            // Ohne Netz nicht bei jedem Takt neu versuchen.
            retryAfter[key] = Date() + 60
        }
    }

    func search(_ query: String) async throws -> [WeatherPlace] {
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        return try OpenMeteo.places(from: await load(OpenMeteo.searchURL(query, language: language)))
    }

    private func load(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(reports) else { return }
        try? FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: cacheURL, options: .atomic)
    }
}
