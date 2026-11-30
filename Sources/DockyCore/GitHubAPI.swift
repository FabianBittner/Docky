import Foundation

/// Eine Antwort der GitHub-API.
public struct GitHubResponse: Sendable {
    public var status: Int
    /// Mit kleingeschriebenen Namen.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }) { first, _ in first }
        self.body = body
    }
}

/// Die REST-Anfragen und Antworten von github.com. Es wird ausschließlich gelesen: Alle Anfragen
/// entstehen hier und sind `GET`.
///
/// Nötige Leserechte eines Fine-grained Tokens: Metadata, Issues, Pull requests, Actions und
/// Commit statuses. Check-Runs sind für solche Tokens nicht freigegeben, deshalb kommt die CI aus
/// den Actions-Läufen und den Commit-Status.
public enum GitHubAPI {
    private static let host = "api.github.com"
    public static let label = "ai-mgr"
    /// So viele Seiten zu je 100 Einträgen werden höchstens gelesen.
    public static let maxPages = 3

    // MARK: - Adressen

    /// Nur an diese Adressen darf der Token gehen.
    public static func isAllowed(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return components.scheme == "https" && components.host == host
            && components.user == nil && components.password == nil && components.port == nil
    }

    /// Eine `GET`-Anfrage; `nil` für jede Adresse außerhalb der API.
    public static func request(_ url: URL, token: String, etag: String? = nil) -> URLRequest? {
        guard isAllowed(url) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("DispatchWidget/1.0", forHTTPHeaderField: "User-Agent")
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        return request
    }

    /// Die Anfrage nach einer Weiterleitung, etwa bei umbenannten Repos; `nil` lehnt sie ab.
    public static func redirect(from original: URLRequest, to url: URL) -> URLRequest? {
        guard isAllowed(url), original.url.map(isAllowed) == true else { return nil }
        var request = original
        request.url = url
        request.httpMethod = "GET"
        return request
    }

    private static func url(_ path: [String], _ query: [(String, String)]) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        // Owner und Name sind geprüft und enthalten nichts, was kodiert werden müsste.
        components.path = "/" + path.joined(separator: "/")
        components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components.url!
    }

    private static func repoURL(
        _ repo: DispatchRepo, _ path: [String], _ query: [(String, String)]
    ) -> URL {
        url(["repos", repo.owner, repo.name] + path, query)
    }

    public static func issuesURL(_ repo: DispatchRepo) -> URL {
        repoURL(repo, ["issues"], [("labels", label), ("state", "open"), ("per_page", "100")])
    }

    public static func pullsURL(_ repo: DispatchRepo) -> URL {
        repoURL(repo, ["pulls"], [("state", "open"), ("per_page", "100")])
    }

    public static func commentsURL(_ repo: DispatchRepo, issue: Int) -> URL {
        repoURL(repo, ["issues", String(issue), "comments"], [("per_page", "100")])
    }

    public static func runsURL(_ repo: DispatchRepo, sha: String) -> URL {
        repoURL(repo, ["actions", "runs"], [("head_sha", sha), ("per_page", "100")])
    }

    public static func statusURL(_ repo: DispatchRepo, sha: String) -> URL {
        repoURL(repo, ["commits", sha, "status"], [("per_page", "100")])
    }

    /// Die Repos, die der Token sehen darf.
    public static var repositoriesURL: URL {
        url(["user", "repos"], [("sort", "pushed"), ("per_page", "100")])
    }

    /// Commit-Kennungen landen in Adressen, deshalb nur Hexziffern.
    public static func isCommit(_ sha: String) -> Bool {
        sha.wholeMatch(of: /[0-9a-fA-F]{7,64}/) != nil
    }

    /// Die nächste Seite laut `Link`-Header.
    public static func nextPage(_ link: String?) -> URL? {
        guard let link else { return nil }
        for match in link.matches(of: /<([^<>]*)>([^<]*)/) where match.2.contains("rel=\"next\"") {
            guard let url = URL(string: String(match.1)), isAllowed(url) else { return nil }
            return url
        }
        return nil
    }

    // MARK: - Antworten

    private static func list<T: Decodable>(_ type: T.Type, _ data: Data) throws -> [T] {
        guard let values = try? JSONDecoder().decode([Lossy<T>].self, from: data) else {
            throw DispatchProblem.invalidResponse
        }
        return values.compactMap(\.value)
    }

    /// Die Issues; GitHub liefert an derselben Stelle auch Pull Requests, die hier entfallen.
    public static func issues(from data: Data) throws -> [DispatchIssue] {
        struct Marker: Decodable {}
        struct Raw: Decodable {
            let number: Int
            let title: String
            let html_url: String
            let updated_at: String
            let pull_request: Marker?
        }
        return try list(Raw.self, data).filter { $0.pull_request == nil }.map {
            DispatchIssue(number: $0.number, title: $0.title, url: $0.html_url, updatedAt: $0.updated_at)
        }
    }

    public static func pulls(from data: Data) throws -> [DispatchPull] {
        struct Repository: Decodable {
            let full_name: String
        }
        struct Head: Decodable {
            let ref: String
            let sha: String
            let repo: Repository?
        }
        struct Raw: Decodable {
            let number: Int
            let html_url: String
            let draft: Bool?
            let body: String?
            let head: Head
        }
        return try list(Raw.self, data).map {
            DispatchPull(
                number: $0.number, url: $0.html_url, isDraft: $0.draft ?? false, body: $0.body ?? "",
                branch: $0.head.ref, headRepo: $0.head.repo?.full_name ?? "", sha: $0.head.sha
            )
        }
    }

    /// Ob unter den Kommentaren die Belegung durch Dispatch ist.
    public static func claim(from data: Data) throws -> Bool {
        struct Raw: Decodable {
            let body: String?
        }
        return try list(Raw.self, data).contains { DispatchLinks.isClaim($0.body ?? "") }
    }

    /// Je Workflow und Auslöser zählt nur der neueste Lauf.
    public static func runs(from data: Data) throws -> DispatchCI {
        struct Run: Decodable {
            let workflow_id: Int
            let event: String?
            let run_number: Int
            let run_attempt: Int?
            let status: String?
            let conclusion: String?
        }
        struct Response: Decodable {
            let workflow_runs: [Lossy<Run>]
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw DispatchProblem.invalidResponse
        }
        let latest = Dictionary(grouping: response.workflow_runs.compactMap(\.value)) {
            "\($0.workflow_id) \($0.event ?? "")"
        }.compactMap { _, runs in
            runs.max { ($0.run_number, $0.run_attempt ?? 1) < ($1.run_number, $1.run_attempt ?? 1) }
        }
        let failures: Set = ["failure", "timed_out", "startup_failure"]
        if latest.contains(where: { failures.contains($0.conclusion ?? "") }) { return .failed }
        if latest.contains(where: { $0.status != "completed" }) { return .pending }
        return latest.contains { $0.conclusion == "success" } ? .passing : .none
    }

    /// Der zusammengefasste Commit-Status.
    public static func status(from data: Data) throws -> DispatchCI {
        struct Response: Decodable {
            let state: String
            let total_count: Int
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw DispatchProblem.invalidResponse
        }
        // Ohne einen einzigen Status meldet GitHub „pending“.
        guard response.total_count > 0 else { return .none }
        return switch response.state {
        case "failure", "error": .failed
        case "success": .passing
        default: .pending
        }
    }

    public static func repositories(from data: Data) throws -> [DispatchRepo] {
        struct Raw: Decodable {
            let full_name: String
        }
        return try list(Raw.self, data).compactMap { DispatchRepo($0.full_name) }
    }
}
