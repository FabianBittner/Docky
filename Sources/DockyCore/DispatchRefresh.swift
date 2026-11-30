import Foundation

// Wann und wie GitHub gefragt wird: sparsam, mit ETags und unter Beachtung der Abfragegrenzen.

public enum DispatchProblem: String, Codable, Error, Equatable, Sendable {
    /// Der Token ist ungültig oder abgelaufen.
    case unauthorized
    /// Dem Token fehlt ein Leserecht.
    case forbidden
    case notFound
    case rateLimited
    case offline
    /// GitHub ist gestört.
    case unavailable
    case invalidResponse
}

/// Eine Sperre für alle Repos: Sie hängt am Token, nicht am Repo.
public struct DispatchBlock: Codable, Equatable, Sendable {
    public var until: Date
    public var problem: DispatchProblem

    public init(until: Date, problem: DispatchProblem) {
        self.until = until
        self.problem = problem
    }
}

/// Die Einträge eines Repos zum Zeitpunkt des Abrufs.
public struct DispatchBoard: Codable, Equatable, Sendable {
    public var fetched: Date
    public var entries: [DispatchEntry]

    public init(fetched: Date, entries: [DispatchEntry]) {
        self.fetched = fetched
        self.entries = entries
    }
}

/// Eine gemerkte Antwort, damit ein `304` genügt.
public struct DispatchPage: Codable, Equatable, Sendable {
    public var etag: String
    /// Das Gelesene, schon auf das Nötige verkleinert.
    public var payload: Data
    public var next: URL?
}

public struct DispatchClaim: Codable, Equatable, Sendable {
    /// Stand des Issues, zu dem die Kommentare gelesen wurden.
    public var updatedAt: String
    public var isClaimed: Bool
}

public struct DispatchRepoCache: Codable, Equatable, Sendable {
    public var board: DispatchBoard?
    /// Ende des letzten vollständigen Versuchs.
    public var lastAttempt: Date?
    /// Pause nach einem Fehlschlag.
    public var retryAt: Date?
    public var problem: DispatchProblem?
    /// Je Issue-Nummer.
    public var claims: [String: DispatchClaim] = [:]
    /// Je Adresse.
    public var pages: [String: DispatchPage] = [:]

    public init() {}
}

/// Der Inhalt von `dispatch.json`. Er enthält nie den Token.
public struct DispatchCache: Codable, Equatable, Sendable {
    /// Je `DispatchRepo.key`.
    public var repos: [String: DispatchRepoCache]
    public var block: DispatchBlock?

    public init(repos: [String: DispatchRepoCache] = [:], block: DispatchBlock? = nil) {
        self.repos = repos
        self.block = block
    }
}

public enum DispatchSchedule {
    /// Mindestabstand zweier Abrufe desselben Repos.
    public static let minimumInterval: TimeInterval = 2 * 60
    public static let offlineDelay: TimeInterval = 60
    public static let unavailableDelay: TimeInterval = 5 * 60
    /// Pause bei fehlenden Rechten oder unbekanntem Repo.
    public static let deniedDelay: TimeInterval = 15 * 60
    /// Mindestpause bei der zweiten Abfragegrenze ohne Zeitangabe.
    public static let secondaryDelay: TimeInterval = 60
    /// Ein abgelehnter Token wird erst viel später wieder versucht; ein neuer hebt die Pause auf.
    public static let unauthorizedDelay: TimeInterval = 60 * 60
    /// Länger wird nie gewartet.
    public static let maxDelay: TimeInterval = 60 * 60

    /// Ob `date` noch bevorsteht. Nach dem Zurückstellen der Uhr läge der Termin sonst beliebig
    /// weit in der Zukunft.
    static func isPending(_ date: Date?, now: Date) -> Bool {
        guard let date else { return false }
        return date > now && date.timeIntervalSince(now) <= maxDelay
    }

    public static func isDue(_ repo: DispatchRepoCache?, block: DispatchBlock?, now: Date) -> Bool {
        if isPending(block?.until, now: now) { return false }
        guard let repo else { return true }
        if isPending(repo.retryAt, now: now) { return false }
        // Nach einem Fehler bestimmt allein `retryAt` den nächsten Versuch.
        guard repo.problem == nil, let last = repo.lastAttempt else { return true }
        // Auch bei zurückgestellter Uhr neu laden.
        return abs(now.timeIntervalSince(last)) >= minimumInterval
    }

    /// Die Repos, die jetzt gefragt werden dürfen, die am längsten wartenden zuerst.
    public static func due(_ repos: [DispatchRepo], cache: DispatchCache, now: Date) -> [DispatchRepo] {
        var seen: Set<DispatchRepo> = []
        return repos
            .filter { seen.insert($0).inserted && isDue(cache.repos[$0.key], block: cache.block, now: now) }
            .sorted {
                (cache.repos[$0.key]?.lastAttempt ?? .distantPast)
                    < (cache.repos[$1.key]?.lastAttempt ?? .distantPast)
            }
    }

    /// Die Sperre, die eine Antwort für alle weiteren Anfragen verlangt.
    public static func block(after response: GitHubResponse, now: Date) -> DispatchBlock? {
        func limited(_ delay: TimeInterval) -> DispatchBlock {
            DispatchBlock(until: now + min(max(delay, 1), maxDelay), problem: .rateLimited)
        }
        if response.status == 401 {
            return DispatchBlock(until: now + unauthorizedDelay, problem: .unauthorized)
        }
        let isRefused = response.status == 403 || response.status == 429
        if isRefused, let seconds = response.headers["retry-after"].flatMap(TimeInterval.init) {
            return limited(seconds)
        }
        if response.headers["x-ratelimit-remaining"] == "0" {
            let reset = response.headers["x-ratelimit-reset"].flatMap(TimeInterval.init)
                .map { Date(timeIntervalSince1970: $0).timeIntervalSince(now) }
            return limited(max(reset ?? secondaryDelay, 1))
        }
        if response.status == 429 { return limited(secondaryDelay) }
        // Die zweite Grenze nennt sich manchmal nur im Text.
        if response.status == 403,
           String(decoding: response.body, as: UTF8.self).localizedCaseInsensitiveContains("rate limit") {
            return limited(secondaryDelay)
        }
        return nil
    }

    static func delay(after problem: DispatchProblem) -> TimeInterval {
        switch problem {
        case .offline: offlineDelay
        case .forbidden, .notFound: deniedDelay
        case .unauthorized: unauthorizedDelay
        case .rateLimited: secondaryDelay
        case .unavailable, .invalidResponse: unavailableDelay
        }
    }
}

/// Eine Kette von Abfragen: nacheinander, wie GitHub es verlangt.
public struct DispatchFetcher: Sendable {
    public typealias Send = @Sendable (URLRequest) async throws -> GitHubResponse

    /// So viele Issues werden je Abruf höchstens auf eine Belegung geprüft.
    public static let commentLimit = 20
    /// Für so viele Pull Requests wird je Abruf höchstens die CI gelesen.
    public static let pullLimit = 30

    private let token: String
    private let send: Send
    private let now: @Sendable () -> Date
    /// Wird vor jeder einzelnen Anfrage gefragt.
    private let mayContinue: @Sendable () async -> Bool

    public init(
        token: String, send: @escaping Send, now: @escaping @Sendable () -> Date = { Date() },
        mayContinue: @escaping @Sendable () async -> Bool = { true }
    ) {
        self.token = token
        self.send = send
        self.now = now
        self.mayContinue = mayContinue
    }

    public struct Result: Sendable {
        public var repo: DispatchRepoCache
        public var block: DispatchBlock?
    }

    private struct Interrupted: Error {}

    private struct Session {
        var cache: DispatchRepoCache
        var block: DispatchBlock?
        var used: Set<String> = []
    }

    /// Erneuert ein Repo. Wird die Kette unterbrochen, bleiben ETags und Belegungen erhalten, der
    /// Stand aber unverändert, und der nächste Takt macht weiter.
    public func refresh(_ repo: DispatchRepo, cache: DispatchRepoCache) async -> Result {
        var session = Session(cache: cache)
        do {
            let entries = try await entries(repo, &session)
            session.cache.board = DispatchBoard(fetched: now(), entries: entries)
            session.cache.problem = nil
            session.cache.retryAt = nil
            session.cache.lastAttempt = now()
            session.cache.pages = session.cache.pages.filter { session.used.contains($0.key) }
        } catch is Interrupted {
        } catch {
            let problem = error as? DispatchProblem ?? .offline
            // Eine Sperre gilt für alle; das Repo selbst hat dann nichts falsch gemacht.
            if session.block == nil {
                session.cache.problem = problem
                session.cache.retryAt = now() + DispatchSchedule.delay(after: problem)
                session.cache.lastAttempt = now()
            }
        }
        return Result(repo: session.cache, block: session.block)
    }

    /// Die Repos, die der Token sehen darf.
    public func repositories() async -> (repos: Swift.Result<[DispatchRepo], DispatchProblem>, block: DispatchBlock?) {
        var session = Session(cache: DispatchRepoCache())
        do {
            let repos = try await pages(GitHubAPI.repositoriesURL, &session, parse: {
                try GitHubAPI.repositories(from: $0).map(\.fullName)
            })
            return (.success(repos.flatMap { $0 }.compactMap(DispatchRepo.init)), session.block)
        } catch {
            return (.failure(error as? DispatchProblem ?? .offline), session.block)
        }
    }

    private func entries(_ repo: DispatchRepo, _ session: inout Session) async throws -> [DispatchEntry] {
        let issues = try await pages(GitHubAPI.issuesURL(repo), &session, parse: GitHubAPI.issues)
            .flatMap { $0 }
        // Ohne Issues sind weitere Anfragen unnötig.
        guard !issues.isEmpty else {
            session.cache.claims = [:]
            return []
        }
        let pulls = try await pages(GitHubAPI.pullsURL(repo), &session, parse: GitHubAPI.pulls)
            .flatMap { $0 }
        let assigned = DispatchLinks.assign(pulls, to: issues, repo: repo)

        var results: [String: DispatchCI] = [:]
        let commits = Set(assigned.values.flatMap { $0 }).sorted { $0.number > $1.number }
        for pull in commits.prefix(Self.pullLimit) where GitHubAPI.isCommit(pull.sha) {
            let runs = try await page(GitHubAPI.runsURL(repo, sha: pull.sha), &session, parse: GitHubAPI.runs)
            let status = try await page(
                GitHubAPI.statusURL(repo, sha: pull.sha), &session, parse: GitHubAPI.status
            )
            results[pull.sha] = .combined(runs.value, status.value)
        }

        var claims = session.cache.claims.filter { key, _ in issues.contains { String($0.number) == key } }
        session.cache.claims = claims
        var lookups = 0
        for issue in issues where assigned[issue.number] == nil {
            let key = String(issue.number)
            guard claims[key]?.updatedAt != issue.updatedAt, lookups < Self.commentLimit else { continue }
            lookups += 1
            // Ohne eigene ETags: Gelesen wird ohnehin nur nach einer Änderung.
            let found = try await pages(
                GitHubAPI.commentsURL(repo, issue: issue.number), &session, remember: false,
                parse: GitHubAPI.claim
            )
            claims[key] = DispatchClaim(updatedAt: issue.updatedAt, isClaimed: found.contains(true))
            session.cache.claims = claims
        }

        return DispatchEntry.sorted(issues.map { issue in
            let checked = (assigned[issue.number] ?? []).map {
                DispatchCheckedPull(pull: $0, ci: results[$0.sha] ?? .none)
            }
            let resolved = DispatchState.resolve(
                pulls: checked, isClaimed: claims[String(issue.number)]?.isClaimed ?? false
            )
            return DispatchEntry(
                repo: repo.fullName, number: issue.number, title: issue.title, state: resolved.state,
                issueURL: issue.url, pullNumber: resolved.pull?.number, pullURL: resolved.pull?.url,
                updatedAt: issue.updatedAt
            )
        })
    }

    private func pages<T: Codable>(
        _ url: URL, _ session: inout Session, remember: Bool = true, parse: (Data) throws -> T
    ) async throws -> [T] {
        var result: [T] = []
        var next: URL? = url
        while let current = next, result.count < GitHubAPI.maxPages {
            let page = try await page(current, &session, remember: remember, parse: parse)
            result.append(page.value)
            next = page.next
        }
        return result
    }

    private func page<T: Codable>(
        _ url: URL, _ session: inout Session, remember: Bool = true, parse: (Data) throws -> T
    ) async throws -> (value: T, next: URL?) {
        // Nach einer Sperre geht in dieser Kette nichts mehr hinaus.
        if let block = session.block { throw block.problem }
        guard await mayContinue() else { throw Interrupted() }

        let key = url.absoluteString
        let stored = remember ? session.cache.pages[key] : nil
        let known = stored.flatMap { page in
            (try? JSONDecoder().decode(T.self, from: page.payload)).map { (page: page, value: $0) }
        }
        guard let request = GitHubAPI.request(url, token: token, etag: known?.page.etag) else {
            throw DispatchProblem.invalidResponse
        }
        let response: GitHubResponse
        do {
            response = try await send(request)
        } catch {
            // Beim Anhalten abgebrochene Anfragen sind kein Fehler.
            if Task.isCancelled { throw Interrupted() }
            throw DispatchProblem.offline
        }
        session.block = DispatchSchedule.block(after: response, now: now())
        let link = response.headers["link"]

        switch response.status {
        case 200:
            let value = try parse(response.body)
            let next = GitHubAPI.nextPage(link)
            if remember, let etag = response.headers["etag"], let payload = try? JSONEncoder().encode(value) {
                session.cache.pages[key] = DispatchPage(etag: etag, payload: payload, next: next)
                session.used.insert(key)
            } else {
                session.cache.pages[key] = nil
            }
            return (value, next)
        case 304:
            guard let known else { throw DispatchProblem.invalidResponse }
            session.used.insert(key)
            return (known.value, link == nil ? known.page.next : GitHubAPI.nextPage(link))
        default:
            if let block = session.block { throw block.problem }
            switch response.status {
            case 403: throw DispatchProblem.forbidden
            // 410: Issues sind im Repo abgeschaltet.
            case 404, 410: throw DispatchProblem.notFound
            case 500...599: throw DispatchProblem.unavailable
            default: throw DispatchProblem.invalidResponse
            }
        }
    }
}

extension DispatchPull: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(number)
        hasher.combine(sha)
    }
}
