import DockyCore
import Foundation
import Observation

/// Holt den Stand der Issues von GitHub und merkt ihn sich in `dispatch.json`.
@MainActor @Observable
final class DispatchService {
    private(set) var cache = DispatchCache()
    private(set) var tokenState = TokenState.unread
    /// Der Schlüsselbund ließ sich zuletzt nicht beschreiben.
    private(set) var storeFailed = false

    /// Ob ein Widget im Dock dieses Repo noch zeigt. Vom `AppModel` gesetzt und vor jeder
    /// Anfrage gefragt.
    @ObservationIgnored var isConfigured: (DispatchRepo) -> Bool = { _ in false }

    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private let store: any TokenStore
    @ObservationIgnored private var token: String?
    /// Steigt mit jedem Tokenwechsel; ältere Antworten zählen nicht mehr.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Das Dock ist verschwunden.
    @ObservationIgnored private var isPaused = true
    /// Die Repos aus dem letzten Takt.
    @ObservationIgnored private var wanted: [DispatchRepo] = []
    @ObservationIgnored private var isReading = false

    init(cacheURL: URL, store: any TokenStore = KeychainTokenStore()) {
        self.cacheURL = cacheURL
        self.store = store
        // Nur ein Zwischenspeicher: Unlesbares wird beim nächsten Abruf ersetzt.
        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode(DispatchCache.self, from: data) {
            cache = cached
        }
    }

    func display(_ options: DispatchOptions, now: Date = Date()) -> DispatchDisplay {
        DispatchDisplay.make(options: options, token: tokenState, cache: cache, now: now)
    }

    /// Darf beliebig oft aufgerufen werden. Eine leere Liste, etwa aus Notch oder Launcher,
    /// ändert nichts.
    func refresh(_ repos: [DispatchRepo]) {
        guard !repos.isEmpty else { return }
        wanted = repos
        isPaused = false
        // Von selbst wird der Schlüsselbund nur einmal je Start gelesen, und nie mit Dialog.
        if tokenState == .unread {
            readToken(allowsInteraction: false)
        } else {
            start()
        }
    }

    /// Bricht die laufende Kette ab.
    func pause() {
        isPaused = true
        cancel()
    }

    // MARK: - Token

    /// Liest den Token abseits des Main-Threads. Mit `allowsInteraction` nur auf Knopfdruck:
    /// Dann darf macOS um Zustimmung fragen.
    func readToken(allowsInteraction: Bool) {
        guard !isReading else { return }
        isReading = true
        let store = store
        let generation = generation
        Task {
            let read = await Task.detached { store.read(allowsInteraction: allowsInteraction) }.value
            isReading = false
            // Inzwischen wurde ein Token gespeichert oder gelöscht.
            guard generation == self.generation else { return }
            if case let .token(value) = read { token = value }
            tokenState = TokenState(read)
            // Nach der Freigabe zählt eine alte Ablehnung nicht mehr.
            if allowsInteraction, token != nil, cache.block?.problem == .unauthorized { reset() }
            start()
        }
    }

    /// Ersetzt den Token. `false`, wenn der Schlüsselbund ihn nicht annimmt.
    @discardableResult
    func save(token new: String) async -> Bool {
        reset()
        // Während des Speicherns gilt keiner der beiden.
        token = nil
        let store = store
        let saved = await Task.detached { (try? store.save(new)) != nil }.value
        // Antworten, die währenddessen mit dem alten Token begannen, verfallen auch.
        reset()
        storeFailed = !saved
        token = saved ? new : nil
        // Nach einem Fehlschlag ist offen, was im Schlüsselbund steht; von selbst wird nicht
        // erneut gelesen.
        tokenState = saved ? .available : .locked
        start()
        return saved
    }

    /// Entfernt Schlüsselbund-Eintrag und Zwischenspeicher.
    func deleteToken() async {
        reset()
        token = nil
        tokenState = .missing
        let store = store
        let deleted = await Task.detached { (try? store.delete()) != nil }.value
        reset()
        token = nil
        storeFailed = !deleted
        tokenState = deleted ? .missing : .locked
    }

    /// Bricht Abrufe ab und vergisst Zwischenspeicher und Sperren.
    private func reset() {
        generation += 1
        cancel()
        cache = DispatchCache()
        try? FileManager.default.removeItem(at: cacheURL)
    }

    // MARK: - Abrufen

    private func cancel() {
        task?.cancel()
        task = nil
    }

    /// Höchstens eine Kette läuft, deshalb nie zwei Abrufe desselben Repos.
    private func start() {
        guard task == nil, !isPaused, let token else { return }
        guard !DispatchSchedule.due(wanted.filter(isConfigured), cache: cache, now: Date()).isEmpty
        else { return }
        let generation = generation
        task = Task { [weak self] in
            await self?.run(token: token, generation: generation)
            // Eine abgebrochene Kette gehört nicht mehr hierher.
            if !Task.isCancelled { self?.task = nil }
        }
    }

    private func run(token: String, generation: Int) async {
        while !Task.isCancelled, !isPaused, generation == self.generation {
            let due = DispatchSchedule.due(wanted.filter(isConfigured), cache: cache, now: Date())
            guard let repo = due.first else { return }
            let fetcher = DispatchFetcher(token: token, send: GitHubSession.send, mayContinue: { [weak self] in
                await self?.mayContinue(repo, generation: generation) ?? false
            })
            let before = cache.repos[repo.key] ?? DispatchRepoCache()
            let result = await fetcher.refresh(repo, cache: before)
            // Verworfen, wenn der Token gewechselt hat oder schon eine neue Kette läuft.
            guard generation == self.generation, !Task.isCancelled || task == nil else { return }
            cache.repos[repo.key] = result.repo
            if let block = result.block {
                cache.block = block
            } else if result.repo != before {
                cache.block = nil
            }
            save()
            // Unterbrochen: Das Repo wäre sonst sofort wieder an der Reihe.
            if result.block == nil, result.repo.lastAttempt == before.lastAttempt { return }
        }
    }

    private func mayContinue(_ repo: DispatchRepo, generation: Int) -> Bool {
        !Task.isCancelled && !isPaused && generation == self.generation && isConfigured(repo)
    }

    /// Die Repos, die der Token sehen darf; nur auf Knopfdruck.
    func repositories() async -> Result<[DispatchRepo], DispatchProblem> {
        if token == nil {
            let store = store
            let started = generation
            let read = await Task.detached { store.read(allowsInteraction: false) }.value
            guard started == generation else { return .failure(.unauthorized) }
            if case let .token(value) = read { token = value }
            tokenState = TokenState(read)
        }
        guard let token else { return .failure(.unauthorized) }
        if let block = cache.block, block.until > Date() { return .failure(block.problem) }
        let started = generation
        let result = await DispatchFetcher(token: token, send: GitHubSession.send).repositories()
        guard started == generation else { return .failure(.unauthorized) }
        if let block = result.block {
            cache.block = block
            save()
        }
        return result.repos
    }

    /// Nur für den Benutzer lesbar: Die Titel können aus privaten Repos stammen.
    private func save() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        let files = FileManager.default
        try? files.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Schon mit den Rechten anlegen, dann an den Platz schieben.
        let temporary = cacheURL.appendingPathExtension("tmp")
        try? files.removeItem(at: temporary)
        guard files.createFile(
            atPath: temporary.path(percentEncoded: false), contents: data,
            attributes: [.posixPermissions: 0o600]
        ) else { return }
        if rename(temporary.path(percentEncoded: false), cacheURL.path(percentEncoded: false)) != 0 {
            try? files.removeItem(at: temporary)
        }
    }
}

/// Die Netzanfragen: ohne Cookies und ohne eigenen Zwischenspeicher, denn die ETags verwaltet
/// `DispatchFetcher`.
private enum GitHubSession {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        return URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
    }()

    static let send: DispatchFetcher.Send = { request in
        // Anfragen entstehen nur in `GitHubAPI`; geprüft wird trotzdem noch einmal.
        guard request.httpMethod == "GET", request.url.map(GitHubAPI.isAllowed) == true else {
            throw URLError(.unsupportedURL)
        }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var headers: [String: String] = [:]
        for (name, value) in response.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name] = value }
        }
        return GitHubResponse(status: response.statusCode, headers: headers, body: data)
    }
}

/// Folgt Weiterleitungen nur innerhalb von api.github.com, damit der Token nirgends sonst landet.
private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let original = task.originalRequest, let url = request.url else {
            return completionHandler(nil)
        }
        completionHandler(GitHubAPI.redirect(from: original, to: url))
    }
}
