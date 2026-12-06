import Foundation

/// Woher Haltestellen und Abfahrten kommen.
public protocol TransitProvider: Sendable {
    func searchStops(_ query: String) async throws -> [TransitStop]
    /// - Parameter now: Zeitpunkt des Abrufs, den das Ergebnis trägt.
    func departures(stop: TransitStop, now: Date) async throws -> TransitBoard
}

public enum TransitError: Error, Equatable {
    /// Der Dienst ist überlastet oder gestört.
    case unavailable
    /// Die Antwort ist nicht zu lesen.
    case invalidResponse
}

/// Anfragen und Antworten von v6.bvg.transport.rest, ersatzweise v6.vbb.transport.rest (beide
/// inoffiziell, ohne Schlüssel, gleiche API). Die BVG-Adresse deckt den ganzen VBB-Raum ab und
/// antwortet auf Suchen schnell; die VBB-Adresse braucht dafür oft über 20 Sekunden.
public struct VBBTransportRest: TransitProvider {
    /// Liefert Inhalt und HTTP-Status; der zweite Wert ist das Zeitlimit in Sekunden.
    public typealias Fetch = @Sendable (URL, TimeInterval) async throws -> (Data, Int)

    /// Reihenfolge, in der Adressen versucht werden.
    public static let defaultBases = [
        URL(string: "https://v6.bvg.transport.rest")!, URL(string: "https://v6.vbb.transport.rest")!,
    ]
    /// Je Versuch; kurz, damit die nächste Adresse noch rechtzeitig antwortet.
    public static let searchTimeout: TimeInterval = 8
    public static let departuresTimeout: TimeInterval = 15

    private let bases: [URL]
    private let fetch: Fetch

    public init(bases: [URL] = VBBTransportRest.defaultBases, fetch: @escaping Fetch) {
        self.bases = bases
        self.fetch = fetch
    }

    public func searchStops(_ query: String) async throws -> [TransitStop] {
        try Self.stops(from: await load(timeout: Self.searchTimeout) { Self.searchURL(query, base: $0) })
    }

    public func departures(stop: TransitStop, now: Date) async throws -> TransitBoard {
        try Self.board(
            from: await load(timeout: Self.departuresTimeout) { Self.departuresURL(stop, base: $0) },
            fetched: now
        )
    }

    /// Probiert die Adressen der Reihe nach; geworfen wird der Fehler des letzten Versuchs.
    private func load(timeout: TimeInterval, url: (URL) -> URL) async throws -> Data {
        var lastError: Error = TransitError.unavailable
        for base in bases {
            do {
                return try await load(url(base), timeout: timeout)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if (error as? URLError)?.code == .cancelled { throw error }
                lastError = error
            }
        }
        throw lastError
    }

    private func load(_ url: URL, timeout: TimeInterval) async throws -> Data {
        let (data, status) = try await fetch(url, timeout)
        switch status {
        case 200: return data
        case 429, 500...599: throw TransitError.unavailable
        default: throw TransitError.invalidResponse
        }
    }

    public static func searchURL(_ query: String, base: URL = defaultBases[0]) -> URL {
        url(base.appending(path: "locations"), [
            .init(name: "query", value: query), .init(name: "results", value: "8"),
            .init(name: "addresses", value: "false"), .init(name: "poi", value: "false"),
        ])
    }

    public static func departuresURL(_ stop: TransitStop, base: URL = defaultBases[0]) -> URL {
        // `results` darf die 90 Minuten nicht kürzen, sonst fehlen Filtern und Fußweg Fahrten: Am
        // Alexanderplatz sind es morgens gut 300; 40 reichten nur für gut 10 Minuten.
        // Komprimiert sind das etwa 25 kB.
        return url(base.appending(path: "stops").appending(component: stop.id).appending(path: "departures"), [
            .init(name: "duration", value: "90"), .init(name: "results", value: "600"),
            .init(name: "remarks", value: "false"),
        ])
    }

    private static func url(_ url: URL, _ query: [URLQueryItem]) -> URL {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = query
        // Ein „+“ läse der Dienst als Leerzeichen, etwa in „S+U“.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    public static func stops(from data: Data) throws -> [TransitStop] {
        struct Location: Decodable {
            let type: String
            let id: String
            let name: String
        }
        guard let locations = try? JSONDecoder().decode([Lossy<Location>].self, from: data) else {
            throw TransitError.invalidResponse
        }
        return locations.compactMap(\.value)
            .filter { ($0.type == "stop" || $0.type == "station") && !$0.id.isEmpty }
            .map { stop(id: $0.id, fullName: $0.name) }
    }

    /// Trennt „S+U Alexanderplatz Bhf (Berlin)“ in Name und Ort.
    static func stop(id: String, fullName: String) -> TransitStop {
        guard let match = fullName.firstMatch(of: /\s*\(([^()]*)\)/) else {
            return TransitStop(id: id, name: fullName)
        }
        var name = fullName
        name.removeSubrange(match.range)
        name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return TransitStop(id: id, name: fullName) }
        return TransitStop(id: id, name: name, place: String(match.1))
    }

    public static func board(from data: Data, fetched: Date) throws -> TransitBoard {
        struct Line: Decodable {
            let name: String
            let product: TransitProduct?
        }
        struct Departure: Decodable {
            let tripId: String
            let line: Line
            let direction: String?
            // Bei Ausfall `null`.
            let when: String?
            let plannedWhen: String?
            /// In Sekunden.
            let delay: Int?
            // Steht nur bei ausgefallenen Fahrten.
            let cancelled: Bool?
            let platform: String?
            let plannedPlatform: String?
        }
        struct Response: Decodable {
            let departures: [Lossy<Departure>]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw TransitError.invalidResponse
        }
        let departures = response.departures.compactMap(\.value).compactMap { raw -> TransitDeparture? in
            let expected = raw.when.flatMap(date)
            // Zusatzfahrten haben unter Umständen keine Planzeit.
            guard let planned = raw.plannedWhen.flatMap(date) ?? expected else { return nil }
            return TransitDeparture(
                tripId: raw.tripId, line: raw.line.name, product: raw.line.product ?? .unknown,
                direction: raw.direction ?? "", planned: planned, expected: expected,
                delaySeconds: raw.delay, isCancelled: raw.cancelled ?? false,
                platform: raw.platform ?? raw.plannedPlatform
            )
        }
        return TransitBoard(fetched: fetched, departures: departures)
    }

    /// ISO 8601 mit Zeitzone, „2026-11-29T23:47:00+01:00“.
    private static func date(_ text: String) -> Date? {
        try? Date(text, strategy: .iso8601)
    }
}
