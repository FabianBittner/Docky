import DockyCore
import Foundation
import Observation

/// Ergebnis der Prüfung eines neuen Symbols.
enum TickerCheck: Equatable {
    case found, notFound, unavailable
}

/// Holt Kurse (öffentlich) und optional die Bestände des eigenen Kraken-Depots. Die Kurse werden
/// in `ticker.json` zwischengespeichert; Schlüssel und Bestände nie.
@MainActor @Observable
final class TickerService {
    /// Öffentliche Kurse. Krypto je Währung („crypto:XBT/EUR“), sonst nach `TickerAsset.id`; Devisen
    /// stehen wie Aktien darin („stock:USDEUR=X“).
    private(set) var quotes: [String: TickerQuote] = [:]
    /// Schlüssel, deren letzter Abruf gescheitert ist.
    private(set) var failed: Set<String> = []
    /// Schlüssel, die der Anbieter nicht kennt.
    private(set) var notFound: Set<String> = []

    // Depot: nur im Speicher.
    private(set) var tokenState = TokenState.unread
    private(set) var storeFailed = false
    private(set) var portfolioProblem: KrakenError?
    private(set) var portfolioFetched: Date?
    @ObservationIgnored private var balances: [String: Double]?
    /// Krypto-Preise und Devisenkurse je Währung, in der ein Widget das Depot zeigt.
    @ObservationIgnored private var portfolioRates: [TickerCurrency: (prices: [String: Double], fx: [String: Double])] = [:]

    @ObservationIgnored private let cacheURL: URL
    @ObservationIgnored private let provider: any TickerProvider
    @ObservationIgnored private let kraken: KrakenPublicAPI
    @ObservationIgnored private let store: any TokenStore
    @ObservationIgnored private let sendPrivate: @Sendable (URLRequest) async throws -> (Data, Int)
    @ObservationIgnored private var credentials: KrakenCredentials?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var wanted: [TickerOptions] = []
    @ObservationIgnored private var wantedPortfolio: Set<TickerCurrency> = []
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private var retryAfter: [String: Date] = [:]
    @ObservationIgnored private var historyFetched: [String: Date] = [:]
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var portfolioTask: Task<Void, Never>?
    @ObservationIgnored private var portfolioRetryAfter: Date?
    @ObservationIgnored private var lastNonce: UInt64 = 0

    init(
        cacheURL: URL,
        fetch: @escaping TickerFetch = TickerSession.fetch,
        store: any TokenStore = KeychainTokenStore(
            service: "local.docky.Docky.kraken", label: "Docky Kraken API-Schlüssel"
        ),
        sendPrivate: @escaping @Sendable (URLRequest) async throws -> (Data, Int) = TickerSession.sendPrivate
    ) {
        self.cacheURL = cacheURL
        provider = DefaultTickerProvider(fetch: fetch)
        kraken = KrakenPublicAPI(fetch: fetch)
        self.store = store
        self.sendPrivate = sendPrivate
        // Nur ein Zwischenspeicher: Unlesbares wird beim nächsten Abruf ersetzt.
        if let data = try? Data(contentsOf: cacheURL),
           let cached = try? JSONDecoder().decode([String: TickerQuote].self, from: data) {
            quotes = TickerQuote.cacheable(cached, now: Date())
        }
    }

    // MARK: - Lesen

    static func key(_ asset: TickerAsset, _ currency: TickerCurrency) -> String {
        asset.kind == .crypto ? "crypto:\(asset.symbol)/\(currency.code)" : asset.id
    }

    /// Der Kurs, wie das Widget ihn zeigt: bei Aktien in die Zielwährung umgerechnet, wenn der
    /// Devisenkurs bekannt ist.
    func quote(for asset: TickerAsset, currency: TickerCurrency) -> TickerQuote? {
        guard let quote = quotes[Self.key(asset, currency)] else { return nil }
        guard asset.kind == .stock else { return quote }
        return TickerConversion.apply(quote, to: currency, rate: rate(from: quote.currency, to: currency))
    }

    func isFailed(_ asset: TickerAsset, currency: TickerCurrency) -> Bool {
        failed.contains(Self.key(asset, currency))
    }

    func isNotFound(_ asset: TickerAsset, currency: TickerCurrency) -> Bool {
        notFound.contains(Self.key(asset, currency))
    }

    private func rate(from: String, to currency: TickerCurrency) -> Double? {
        TickerConversion.symbol(from: from, to: currency.code).flatMap { quotes["stock:" + $0]?.price }
    }

    /// Der Wert des Depots, wenn Bestände bekannt sind.
    func valuation(currency: TickerCurrency) -> KrakenValuation? {
        guard let balances, let rates = portfolioRates[currency] else { return nil }
        return KrakenPortfolio.value(balances: balances, prices: rates.prices, fx: rates.fx, currency: currency)
    }

    // MARK: - Abrufen

    /// Darf beliebig oft aufgerufen werden: gefragt wird je Kurs höchstens einmal je
    /// `TickerSchedule`-Intervall, nach Fehlern erst ab `retryAfter`.
    func refresh(_ options: [TickerOptions], portfolio: Set<TickerCurrency>) {
        wanted = options
        wantedPortfolio = portfolio
        if task == nil, !due(now: Date()).isEmpty {
            task = Task { [weak self] in
                await self?.run()
                // Abgebrochen gehört `task` schon dem Nachfolger.
                if !Task.isCancelled { self?.task = nil }
            }
        }
        refreshPortfolio()
    }

    /// Bricht Abrufe ab (das Dock ist verschwunden oder zeigt kein Kurs-Widget).
    func pause() {
        task?.cancel()
        task = nil
        wanted = []
    }

    /// Das Depot wird nicht mehr gezeigt.
    func pausePortfolio() {
        wantedPortfolio = []
        portfolioTask?.cancel()
        portfolioTask = nil
    }

    private struct Job: Hashable {
        let key: String
        let asset: TickerAsset
        let currency: TickerCurrency
    }

    /// Was jetzt gefragt werden darf: die Merklisten und die Devisenpaare, die Aktien in fremder
    /// Währung brauchen.
    private func due(now: Date) -> [Job] {
        var jobs: [Job] = []
        var seen = Set<String>()
        func add(_ asset: TickerAsset, _ currency: TickerCurrency, interval: TimeInterval) {
            let key = Self.key(asset, currency)
            guard seen.insert(key).inserted, TickerSchedule.shouldFetch(
                isRunning: running.contains(key), fetched: quotes[key]?.fetched, interval: interval,
                retryAfter: retryAfter[key], now: now
            ) else { return }
            jobs.append(Job(key: key, asset: asset, currency: currency))
        }
        for options in wanted {
            for asset in options.assets {
                add(asset, options.currency, interval: TickerSchedule.interval(for: asset.kind == .crypto ? .kraken : .yahoo))
                if asset.kind == .stock, let quote = quotes[asset.id],
                   let symbol = TickerConversion.symbol(from: quote.currency, to: options.currency.code),
                   let fx = TickerAsset(kind: .stock, symbol: symbol) {
                    add(fx, options.currency, interval: TickerSchedule.currencyInterval)
                }
            }
        }
        return jobs
    }

    private func run() async {
        let now = Date()
        let jobs = due(now: now)
        for job in jobs { running.insert(job.key) }
        defer { for job in jobs { running.remove(job.key) } }

        // Krypto: ein Aufruf je Währung, danach die Verläufe nacheinander.
        for currency in TickerCurrency.allCases {
            let crypto = jobs.filter { $0.asset.kind == .crypto && $0.currency == currency }
            guard !crypto.isEmpty, !Task.isCancelled else { continue }
            await loadCrypto(crypto, currency: currency, now: now)
        }
        for job in jobs where job.asset.kind == .stock {
            guard !Task.isCancelled else { return }
            await loadStock(job, now: now)
        }
        save()
    }

    private func loadCrypto(_ jobs: [Job], currency: TickerCurrency, now: Date) async {
        do {
            let found = try await kraken.prices(bases: jobs.map(\.asset.symbol), currency: currency, now: now)
            for job in jobs {
                if var quote = found[job.asset.symbol] {
                    quote.history = quotes[job.key]?.history ?? []
                    quotes[job.key] = quote
                    failed.remove(job.key)
                    notFound.remove(job.key)
                    retryAfter[job.key] = nil
                } else {
                    notFound.insert(job.key)
                    retryAfter[job.key] = now + TickerSchedule.rateLimitedDelay
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            for job in jobs { fail(job.key, error, now: now) }
            return
        }
        // Verläufe: selten und nacheinander.
        for job in jobs where quotes[job.key] != nil {
            guard !Task.isCancelled else { return }
            if let last = historyFetched[job.key], now.timeIntervalSince(last) < TickerSchedule.historyInterval,
               quotes[job.key]?.history.isEmpty == false { continue }
            historyFetched[job.key] = now
            if let points = try? await kraken.history(base: job.asset.symbol, currency: currency) {
                quotes[job.key]?.history = points
            }
        }
    }

    private func loadStock(_ job: Job, now: Date) async {
        do {
            quotes[job.key] = try await provider.quote(job.asset, currency: job.currency, now: now)
            failed.remove(job.key)
            notFound.remove(job.key)
            retryAfter[job.key] = nil
        } catch TickerError.notFound {
            notFound.insert(job.key)
            retryAfter[job.key] = now + TickerSchedule.rateLimitedDelay
        } catch {
            guard !Task.isCancelled else { return }
            fail(job.key, error, now: now)
        }
    }

    private func fail(_ key: String, _ error: any Error, now: Date) {
        failed.insert(key)
        retryAfter[key] = now + TickerSchedule.delay(after: error)
    }

    /// Fragt einmal ab, ob es das Symbol gibt; ein Fund wird gleich übernommen.
    func check(_ asset: TickerAsset, currency: TickerCurrency) async -> TickerCheck {
        let key = Self.key(asset, currency)
        do {
            let now = Date()
            var quote = try await provider.quote(asset, currency: currency, now: now)
            if asset.kind == .crypto { quote.history = quotes[key]?.history ?? quote.history }
            quotes[key] = quote
            failed.remove(key)
            notFound.remove(key)
            retryAfter[key] = nil
            save()
            return .found
        } catch TickerError.notFound {
            return .notFound
        } catch {
            return .unavailable
        }
    }

    private func save() {
        let recent = TickerQuote.cacheable(quotes, now: Date())
        guard let data = try? JSONEncoder().encode(recent) else { return }
        try? FileManager.default.createDirectory(
            at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: cacheURL, options: .atomic)
    }

    // MARK: - Depot

    /// Liest den Schlüssel abseits des Main-Threads. Mit `allowsInteraction` nur auf Knopfdruck:
    /// Dann darf macOS um Zustimmung fragen.
    func readCredentials(allowsInteraction: Bool) {
        guard !isReading else { return }
        isReading = true
        let store = store
        let generation = generation
        Task {
            let read = await Task.detached { store.read(allowsInteraction: allowsInteraction) }.value
            isReading = false
            guard generation == self.generation else { return }
            if case let .token(value) = read {
                credentials = KrakenCredentials(encoded: value)
                tokenState = credentials == nil ? .missing : .available
            } else {
                tokenState = TokenState(read)
            }
            portfolioRetryAfter = nil
            refreshPortfolio()
        }
    }

    /// Ersetzt den Schlüssel. `false`, wenn der Schlüsselbund ihn nicht annimmt.
    @discardableResult
    func save(credentials new: KrakenCredentials) async -> Bool {
        discardPortfolio()
        let store = store
        let encoded = new.encoded
        let saved = await Task.detached { (try? store.save(encoded)) != nil }.value
        discardPortfolio()
        storeFailed = !saved
        credentials = saved ? new : nil
        // Nach einem Fehlschlag ist offen, was im Schlüsselbund steht.
        tokenState = saved ? .available : .locked
        refreshPortfolio()
        return saved
    }

    func deleteCredentials() async {
        discardPortfolio()
        credentials = nil
        tokenState = .missing
        let store = store
        let deleted = await Task.detached { (try? store.delete()) != nil }.value
        discardPortfolio()
        credentials = nil
        storeFailed = !deleted
        tokenState = deleted ? .missing : .locked
    }

    /// Vergisst Bestände, Bewertung und Sperren und bricht Abrufe ab.
    private func discardPortfolio() {
        generation += 1
        portfolioTask?.cancel()
        portfolioTask = nil
        balances = nil
        portfolioRates = [:]
        portfolioFetched = nil
        portfolioProblem = nil
        portfolioRetryAfter = nil
    }

    private func refreshPortfolio() {
        guard !wantedPortfolio.isEmpty else { return }
        // Von selbst wird der Schlüsselbund nur einmal je Start gelesen, und nie mit Dialog.
        if tokenState == .unread {
            readCredentials(allowsInteraction: false)
            return
        }
        guard portfolioTask == nil, let credentials else { return }
        let now = Date()
        guard TickerSchedule.shouldFetch(
            isRunning: false, fetched: wantedPortfolio.allSatisfy { portfolioRates[$0] != nil } ? portfolioFetched : nil,
            interval: TickerSchedule.portfolioInterval, retryAfter: portfolioRetryAfter, now: now
        ) else { return }
        let generation = generation
        let currencies = wantedPortfolio
        portfolioTask = Task { [weak self] in
            await self?.runPortfolio(credentials, currencies: currencies, generation: generation)
            if !Task.isCancelled { self?.portfolioTask = nil }
        }
    }

    private func nextNonce() -> UInt64 {
        lastNonce = max(lastNonce + 1, UInt64(Date().timeIntervalSince1970 * 1000))
        return lastNonce
    }

    private func runPortfolio(
        _ credentials: KrakenCredentials, currencies: Set<TickerCurrency>, generation: Int
    ) async {
        guard let request = KrakenPrivateAPI.balanceRequest(credentials: credentials, nonce: nextNonce()) else { return }
        let now = Date()
        do {
            let (data, status) = try await sendPrivate(request)
            if let problem = KrakenPrivateAPI.error(forStatus: status) { throw problem }
            let raw = try KrakenPrivateAPI.parseBalance(data)
            guard generation == self.generation, !Task.isCancelled else { return }
            let held = KrakenAssets.merged(raw)
            // Preise für das, was gehalten wird: nur im Speicher.
            var rates: [TickerCurrency: (prices: [String: Double], fx: [String: Double])] = [:]
            let crypto = held.keys.filter { !KrakenAssets.isFiat($0) }.sorted()
            for currency in currencies {
                // Scheitert das, gelten die alten Werte weiter; ohne Kurse stünde das Depot fast bei null.
                let prices = try await kraken.prices(bases: crypto, currency: currency, now: now).mapValues(\.price)
                var fx: [String: Double] = [:]
                for fiat in held.keys where KrakenAssets.isFiat(fiat) && fiat != currency.code {
                    guard !Task.isCancelled, let symbol = TickerConversion.symbol(from: fiat, to: currency.code),
                          let asset = TickerAsset(kind: .stock, symbol: symbol),
                          let quote = try? await provider.quote(asset, currency: currency, now: now)
                    else { continue }
                    fx[fiat] = quote.price
                }
                rates[currency] = (prices, fx)
            }
            guard generation == self.generation, !Task.isCancelled else { return }
            balances = raw
            portfolioRates = rates
            portfolioFetched = now
            portfolioProblem = nil
            portfolioRetryAfter = nil
        } catch {
            guard generation == self.generation, !Task.isCancelled else { return }
            let problem = (error as? KrakenError)
                ?? (error as? TickerError == .rateLimited ? .rateLimited : .unavailable)
            portfolioProblem = problem
            portfolioRetryAfter = Date() + TickerSchedule.delay(after: problem)
            // Ohne gültigen Schlüssel gelten alte Bestände nicht mehr.
            if problem == .invalidKey || problem == .permissionDenied { balances = nil }
        }
    }
}

/// Die Netzanfragen: ohne Cookies, ohne Zwischenspeicher, ohne Angaben zur Person. Nichts aus den
/// Anfragen wird protokolliert.
enum TickerSession {
    private static func make(_ delegate: URLSessionTaskDelegate) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (compatible; DockyTicker/1.0)"]
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    private static let publicSession = make(PublicRedirectGuard())
    private static let privateSession = make(NoRedirects())

    static let fetch: TickerFetch = { url, timeout in
        // Anfragen entstehen nur in den APIs; geprüft wird trotzdem noch einmal.
        guard KrakenPublicAPI.isAllowed(url) || YahooChartAPI.isAllowed(url) else {
            throw URLError(.unsupportedURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        let (data, response) = try await publicSession.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response.statusCode)
    }

    /// Der einzige private Aufruf; Weiterleitungen folgt er nie, damit der Schlüssel nirgends landet.
    static let sendPrivate: @Sendable (URLRequest) async throws -> (Data, Int) = { request in
        guard request.url.map(KrakenPrivateAPI.isAllowed) == true else { throw URLError(.unsupportedURL) }
        let (data, response) = try await privateSession.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response.statusCode)
    }
}

/// Folgt Weiterleitungen nur innerhalb der erlaubten Hosts.
private final class PublicRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let url = request.url, KrakenPublicAPI.isAllowed(url) || YahooChartAPI.isAllowed(url) else {
            return completionHandler(nil)
        }
        completionHandler(request)
    }
}

/// Der Aufruf mit Schlüssel wird nie umgeleitet.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
