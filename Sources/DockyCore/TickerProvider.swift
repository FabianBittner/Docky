import Foundation

/// Liefert Inhalt und HTTP-Status; der zweite Wert ist das Zeitlimit in Sekunden.
public typealias TickerFetch = @Sendable (URL, TimeInterval) async throws -> (Data, Int)

/// Woher Kurse kommen.
public protocol TickerProvider: Sendable {
    /// Der Kurs samt Verlauf des Tages. Unbekanntes Symbol: `TickerError.notFound`.
    func quote(_ asset: TickerAsset, currency: TickerCurrency, now: Date) async throws -> TickerQuote
}

// MARK: - Kraken (öffentlich)

/// Die öffentliche Kraken-API, ohne Schlüssel. Nur `GET`, nur auf `api.kraken.com/0/public/`.
public struct KrakenPublicAPI: Sendable {
    public static let host = "api.kraken.com"
    public static let timeout: TimeInterval = 10

    private let fetch: TickerFetch

    public init(fetch: @escaping TickerFetch) {
        self.fetch = fetch
    }

    /// Nur https, ohne Zugangsdaten und Port, nur der öffentliche Teil von Kraken.
    public static func isAllowed(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", c.user == nil, c.password == nil, c.port == nil,
              c.host?.lowercased() == host
        else { return false }
        return c.path.hasPrefix("/0/public/")
    }

    /// „XBT“ und EUR ergeben „XBTEUR“.
    public static func pair(_ base: String, _ currency: TickerCurrency) -> String { base + currency.code }

    public static func tickerURL(pairs: [String]) -> URL? {
        url("/0/public/Ticker", [.init(name: "pair", value: pairs.joined(separator: ","))])
    }

    public static func ohlcURL(pair: String) -> URL? {
        url("/0/public/OHLC", [.init(name: "pair", value: pair), .init(name: "interval", value: "15")])
    }

    private static func url(_ path: String, _ query: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = query
        // Das Komma trennt die Paare und darf nicht umkodiert werden.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "%2C", with: ",")
        guard let url = components.url, isAllowed(url) else { return nil }
        return url
    }

    /// Ordnet Schlüssel der Antwort (etwa „XXBTZEUR“) den angefragten Paaren („XBTEUR“) zu.
    static func requestedPair(for key: String, in pairs: [String]) -> String? {
        for pair in pairs {
            let base = String(pair.dropLast(3)), quote = String(pair.suffix(3))
            let names = [pair, "X\(base)Z\(quote)", "X\(base)\(quote)", "\(base)Z\(quote)"]
            if names.contains(key) { return pair }
        }
        return nil
    }

    /// Fehlertexte wie „EQuery:Unknown asset pair“.
    static func error(from messages: [String]) -> TickerError? {
        guard let first = messages.first(where: { $0.hasPrefix("E") }) else { return nil }
        if first.contains("Unknown asset pair") { return .notFound }
        if first.contains("Rate limit") || first.contains("Too many requests") { return .rateLimited }
        return .unavailable
    }

    /// Kurse je angefragtem Paar. Die Tagesänderung gilt gegenüber `o`, dem Kurs um 0 Uhr UTC.
    public static func parseTicker(_ data: Data, pairs: [String], fetched: Date, currency: TickerCurrency)
        throws -> [String: TickerQuote]
    {
        struct Entry: Decodable {
            let c: [String]?
            let o: String?
        }
        struct Response: Decodable {
            let error: [String]?
            let result: [String: Lossy<Entry>]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw TickerError.invalidResponse
        }
        if let error = error(from: response.error ?? []) { throw error }
        var quotes: [String: TickerQuote] = [:]
        for (key, entry) in response.result ?? [:] {
            guard let pair = requestedPair(for: key, in: pairs),
                  let price = entry.value?.c?.first.flatMap(Double.init), price.isFinite, price > 0
            else { continue }
            quotes[pair] = TickerQuote(
                price: price, currency: currency.code,
                previous: entry.value?.o.flatMap(Double.init).flatMap { $0 > 0 ? $0 : nil },
                fetched: fetched, source: .kraken
            )
        }
        return quotes
    }

    /// Die Kerzen eines Tages; `[Zeit, Eröffnung, Hoch, Tief, Schluss, …]` mit Zahlen als Text.
    public static func parseOHLC(_ data: Data, pair: String) throws -> [TickerPoint] {
        struct Response: Decodable {
            let error: [String]?
            let result: [String: Lossy<[Candle]>]?
        }
        struct Skip: Decodable {
            init(from decoder: any Decoder) throws {}
        }
        struct Candle: Decodable {
            let values: [Double?]
            init(from decoder: any Decoder) throws {
                var c = try decoder.unkeyedContainer()
                var values: [Double?] = []
                while !c.isAtEnd {
                    if let number = try? c.decode(Double.self) {
                        values.append(number)
                    } else if let text = try? c.decode(String.self) {
                        values.append(Double(text))
                    } else if (try? c.decode(Skip.self)) != nil {
                        // Etwas anderes (Bool, Objekt, Liste): überspringen, aber weiterrücken.
                        values.append(nil)
                    } else {
                        break
                    }
                }
                self.values = values
            }
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw TickerError.invalidResponse
        }
        if let error = error(from: response.error ?? []) { throw error }
        for (key, candles) in response.result ?? [:] where requestedPair(for: key, in: [pair]) != nil {
            let points = (candles.value ?? []).compactMap { candle -> TickerPoint? in
                let v = candle.values
                guard v.count > 4, let high = v[2], let low = v[3], let close = v[4],
                      high.isFinite, low.isFinite, close.isFinite
                else { return nil }
                return TickerPoint(low: low, high: high, close: close)
            }
            // 96 Kerzen à 15 Minuten sind ein Tag.
            return Array(points.suffix(96))
        }
        throw TickerError.invalidResponse
    }

    /// Preise mehrerer Währungspaare in einem Aufruf. Kennt Kraken ein Paar nicht, scheitert der
    /// ganze Aufruf; dann wird einzeln gefragt. Fehlende Paare fehlen im Ergebnis.
    public func prices(bases: [String], currency: TickerCurrency, now: Date) async throws -> [String: TickerQuote] {
        let pairs = bases.map { Self.pair($0, currency) }
        guard !pairs.isEmpty else { return [:] }
        let byPair: [String: TickerQuote]
        do {
            byPair = try await tickers(pairs, currency: currency, now: now)
        } catch TickerError.notFound {
            var found: [String: TickerQuote] = [:]
            for pair in pairs where pairs.count > 1 {
                // Nur „unbekannt“ übergehen: Ohne Netz gälten sonst alle Paare als unbekannt.
                do {
                    found.merge(try await tickers([pair], currency: currency, now: now)) { $1 }
                } catch TickerError.notFound {
                    continue
                }
            }
            byPair = found
        }
        return Dictionary(uniqueKeysWithValues: bases.compactMap { base in
            byPair[Self.pair(base, currency)].map { (base, $0) }
        })
    }

    private func tickers(_ pairs: [String], currency: TickerCurrency, now: Date) async throws -> [String: TickerQuote] {
        guard let url = Self.tickerURL(pairs: pairs) else { throw TickerError.invalidResponse }
        let data = try await load(url)
        return try Self.parseTicker(data, pairs: pairs, fetched: now, currency: currency)
    }

    public func history(base: String, currency: TickerCurrency) async throws -> [TickerPoint] {
        let pair = Self.pair(base, currency)
        guard let url = Self.ohlcURL(pair: pair) else { throw TickerError.invalidResponse }
        return try Self.parseOHLC(try await load(url), pair: pair)
    }

    private func load(_ url: URL) async throws -> Data {
        let (data, status) = try await fetch(url, Self.timeout)
        switch status {
        case 200: return data
        case 429: throw TickerError.rateLimited
        default: throw TickerError.unavailable
        }
    }
}

// MARK: - Yahoo (inoffiziell)

/// Die inoffizielle Chart-Schnittstelle von Yahoo Finance. Nur `GET`, nur auf `query1` und
/// `query2.finance.yahoo.com`.
public struct YahooChartAPI: Sendable {
    public static let hosts = ["query1.finance.yahoo.com", "query2.finance.yahoo.com"]
    public static let timeout: TimeInterval = 10

    /// Aktien („SAP.DE“, „BRK-B“), Indizes („^GDAXI“) und Devisen („USDEUR=X“).
    static var symbolPattern: Regex<Substring> { /[A-Z0-9^][A-Z0-9.\-=]{0,14}/ }

    private let fetch: TickerFetch

    public init(fetch: @escaping TickerFetch) {
        self.fetch = fetch
    }

    public static func isAllowed(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", c.user == nil, c.password == nil, c.port == nil,
              let host = c.host?.lowercased(), hosts.contains(host)
        else { return false }
        return c.path.hasPrefix("/v8/finance/chart/")
    }

    /// Das Symbol steht als eine Pfadkomponente in der Adresse.
    public static func url(symbol: String, host: String = hosts[0]) -> URL? {
        guard symbol.wholeMatch(of: symbolPattern) != nil else { return nil }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        guard let encoded = symbol.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = "/v8/finance/chart/" + encoded
        components.queryItems = [.init(name: "range", value: "1d"), .init(name: "interval", value: "5m")]
        guard let url = components.url, isAllowed(url) else { return nil }
        return url
    }

    /// Überspringt Kerzen ohne Werte. Kurse in Hundertsteln (etwa Pence) werden umgerechnet.
    public static func parse(_ data: Data, fetched: Date) throws -> TickerQuote {
        struct Meta: Decodable {
            let currency: String?
            let regularMarketPrice: Double?
            let chartPreviousClose: Double?
            let previousClose: Double?
            let regularMarketTime: Double?
        }
        struct Series: Decodable {
            let high: [Double?]?
            let low: [Double?]?
            let close: [Double?]?
        }
        struct Item: Decodable {
            let meta: Meta?
            let indicators: Indicators?
        }
        struct Indicators: Decodable { let quote: [Series]? }
        struct Failure: Decodable {}
        struct Chart: Decodable {
            let result: [Item]?
            let error: Failure?
        }
        struct Response: Decodable { let chart: Chart }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw TickerError.invalidResponse
        }
        if response.chart.error != nil { throw TickerError.notFound }
        guard let item = response.chart.result?.first, let meta = item.meta,
              var currency = meta.currency, !currency.isEmpty
        else { throw TickerError.invalidResponse }

        let series = item.indicators?.quote?.first
        let closes = series?.close ?? []
        var points: [TickerPoint] = []
        for (index, close) in closes.enumerated() {
            guard let close, close.isFinite else { continue }
            let high = (series?.high?.indices.contains(index) == true ? series?.high?[index] : nil) ?? close
            let low = (series?.low?.indices.contains(index) == true ? series?.low?[index] : nil) ?? close
            points.append(TickerPoint(low: min(low, close), high: max(high, close), close: close))
        }
        guard var price = meta.regularMarketPrice ?? points.last?.close, price.isFinite else {
            throw TickerError.invalidResponse
        }
        var previous = meta.previousClose ?? meta.chartPreviousClose
        // London notiert in Pence, Johannesburg in Cent, Tel Aviv in Agorot.
        if let whole = ["GBp": "GBP", "GBX": "GBP", "ZAc": "ZAR", "ILA": "ILS"][currency] {
            currency = whole
            price /= 100
            previous = previous.map { $0 / 100 }
            points = points.map { TickerPoint(low: $0.low / 100, high: $0.high / 100, close: $0.close / 100) }
        }
        return TickerQuote(
            price: price, currency: currency.uppercased(), previous: previous, history: points,
            marketTime: meta.regularMarketTime.map { Date(timeIntervalSince1970: $0) },
            fetched: fetched, source: .yahoo
        )
    }

    /// Probiert `query1`, dann `query2`. Ein unbekanntes Symbol ist kein Grund für einen zweiten Versuch.
    public func quote(symbol: String, now: Date) async throws -> TickerQuote {
        var lastError: Error = TickerError.unavailable
        for host in Self.hosts {
            guard let url = Self.url(symbol: symbol, host: host) else { throw TickerError.notFound }
            do {
                let (data, status) = try await fetch(url, Self.timeout)
                switch status {
                case 200: return try Self.parse(data, fetched: now)
                case 404: throw TickerError.notFound
                case 429: throw TickerError.rateLimited
                default: throw TickerError.unavailable
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch TickerError.notFound {
                throw TickerError.notFound
            } catch {
                if (error as? URLError)?.code == .cancelled { throw error }
                lastError = error
            }
        }
        throw lastError
    }
}

/// Krypto über Kraken, alles andere über Yahoo.
public struct DefaultTickerProvider: TickerProvider {
    private let kraken: KrakenPublicAPI
    private let yahoo: YahooChartAPI

    public init(fetch: @escaping TickerFetch) {
        kraken = KrakenPublicAPI(fetch: fetch)
        yahoo = YahooChartAPI(fetch: fetch)
    }

    public func quote(_ asset: TickerAsset, currency: TickerCurrency, now: Date) async throws -> TickerQuote {
        switch asset.kind {
        case .stock:
            return try await yahoo.quote(symbol: asset.symbol, now: now)
        case .crypto:
            guard var quote = try await kraken.prices(bases: [asset.symbol], currency: currency, now: now)[asset.symbol]
            else { throw TickerError.notFound }
            quote.history = (try? await kraken.history(base: asset.symbol, currency: currency)) ?? []
            return quote
        }
    }
}
