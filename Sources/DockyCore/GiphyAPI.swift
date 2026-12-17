import Foundation

/// Ein Treffer der GIF-Suche.
public struct GiphyResult: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    /// Standbild für die Trefferliste.
    public let preview: URL
    /// Das animierte GIF (200 Pixel breit, klein genug für die Kacheln).
    public let download: URL
}

public enum GiphyError: Error, Equatable, Sendable {
    /// Der Schlüssel fehlt oder wurde abgelehnt.
    case invalidKey
    case rateLimited
    case unavailable
}

/// Die Suche nach animierten GIFs bei Giphy. Es gibt nur `GET`-Anfragen, der Schlüssel geht nur
/// an `api.giphy.com`, Bilder kommen nur von Giphy-Servern.
public enum GiphyAPI {
    private static let apiHost = "api.giphy.com"
    public static let limit = 24

    /// Die bereinigte Eingabe, wenn sie ein Schlüssel sein kann.
    public static func normalizedKey(_ input: String) -> String? {
        let key = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.wholeMatch(of: /[A-Za-z0-9]{16,64}/) != nil ? key : nil
    }

    /// Nur https, ohne Zugangsdaten und Port, nur bei Giphy.
    public static func isAllowed(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", c.user == nil, c.password == nil, c.port == nil,
              let host = c.host?.lowercased()
        else { return false }
        return host == apiHost || host == "giphy.com" || host.hasSuffix(".giphy.com")
    }

    /// Eine Suche; ohne Suchbegriff die beliebtesten GIFs.
    public static func searchRequest(query: String, key: String) -> URLRequest? {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents()
        components.scheme = "https"
        components.host = apiHost
        components.path = term.isEmpty ? "/v1/gifs/trending" : "/v1/gifs/search"
        var items = [
            URLQueryItem(name: "api_key", value: key),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "rating", value: "pg-13"),
        ]
        if !term.isEmpty { items.append(URLQueryItem(name: "q", value: term)) }
        components.queryItems = items
        guard let url = components.url, isAllowed(url) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("GifSearch/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Ein Bild von Giphy; `nil` für jede andere Adresse.
    public static func imageRequest(_ url: URL) -> URLRequest? {
        guard isAllowed(url) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        request.setValue("GifSearch/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    public static func error(forStatus status: Int) -> GiphyError? {
        switch status {
        case 200..<300: nil
        case 401, 403: .invalidKey
        case 429: .rateLimited
        default: .unavailable
        }
    }

    /// Unlesbare Treffer und solche mit fremden Adressen werden übersprungen.
    public static func parse(_ data: Data) throws -> [GiphyResult] {
        struct Image: Decodable { let url: String? }
        struct Images: Decodable {
            let fixed_width: Image?
            let fixed_width_still: Image?
        }
        struct Entry: Decodable {
            let id: String?
            let title: String?
            let images: Images?
        }
        struct Response: Decodable { let data: [Lossy<Entry>] }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw GiphyError.unavailable
        }
        return response.data.compactMap { entry in
            guard let entry = entry.value, let id = entry.id, !id.isEmpty,
                  let download = entry.images?.fixed_width?.url.flatMap(URL.init(string:)),
                  let preview = entry.images?.fixed_width_still?.url.flatMap(URL.init(string:)) ?? Optional(download),
                  isAllowed(download), isAllowed(preview)
            else { return nil }
            return GiphyResult(
                id: id, title: entry.title ?? "", preview: preview, download: download
            )
        }
    }
}
