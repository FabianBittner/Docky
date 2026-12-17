import CoreGraphics
import Foundation

public enum TickerStyle: String, Codable, CaseIterable, Sendable {
    /// Der erste Wert der Liste (bei Depot die Summe).
    case small
    /// Bis zu drei Zeilen mit Verlauf.
    case wide

    public var widthFactor: CGFloat {
        switch self {
        case .small: WidgetWidth.square
        case .wide: WidgetWidth.wide
        }
    }

    /// So viele Zeilen zeigt das Widget.
    public var rows: Int {
        switch self {
        case .small: 1
        case .wide: 3
        }
    }
}

public enum TickerCurrency: String, Codable, CaseIterable, Sendable {
    case eur = "EUR"
    case usd = "USD"

    public var code: String { rawValue }
}

public enum TickerAssetKind: String, Codable, CaseIterable, Sendable {
    case crypto, stock
}

/// Ein Eintrag der Merkliste. Das Symbol ist das des Anbieters: bei Krypto Kraken („XBT“), bei
/// Aktien Yahoo („SAP.DE“).
public struct TickerAsset: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var kind: TickerAssetKind
    public var symbol: String
    /// Was das Widget anzeigt („BTC“ statt „XBT“).
    public var name: String

    public var id: String { "\(kind.rawValue):\(symbol)" }

    /// Nur gültige Symbole: Krypto Buchstaben und Ziffern, Aktien zusätzlich `. - ^ =`.
    public init?(kind: TickerAssetKind, symbol input: String) {
        guard let symbol = Self.normalizedSymbol(input, kind: kind) else { return nil }
        self.kind = kind
        self.symbol = symbol
        name = kind == .crypto ? KrakenAssets.display(symbol) : symbol
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind: TickerAssetKind = c.tolerant(.kind, .stock)
        guard let asset = TickerAsset(kind: kind, symbol: c.tolerant(.symbol, "")) else {
            throw DecodingError.dataCorruptedError(
                forKey: .symbol, in: c, debugDescription: "Unbrauchbares Symbol"
            )
        }
        self = asset
    }

    /// Großbuchstaben, ohne Leerraum; „BTC“ heißt bei Kraken „XBT“, „DOGE“ „XDG“.
    public static func normalizedSymbol(_ input: String, kind: TickerAssetKind) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch kind {
        case .crypto:
            guard text.wholeMatch(of: /[A-Z0-9]{2,10}/) != nil else { return nil }
            // Kraken antwortet auch auf „DOGEEUR“ mit „XDGEUR“.
            return switch text {
            case "BTC": "XBT"
            case "DOGE": "XDG"
            default: text
            }
        case .stock:
            return text.wholeMatch(of: YahooChartAPI.symbolPattern) != nil ? text : nil
        }
    }
}

public struct TickerOptions: Codable, Equatable, Sendable {
    public static let maxAssets = 12

    public var style: TickerStyle
    public var assets: [TickerAsset]
    public var currency: TickerCurrency
    /// Zeigt den Wert des eigenen Kraken-Depots.
    public var showsPortfolio: Bool
    /// Beträge des Depots erscheinen als „••••“.
    public var hidesAmounts: Bool

    public init(
        style: TickerStyle = .wide, assets: [TickerAsset] = [], currency: TickerCurrency = .eur,
        showsPortfolio: Bool = false, hidesAmounts: Bool = false
    ) {
        self.style = style
        var seen = Set<String>()
        self.assets = assets.filter { seen.insert($0.id).inserted }.prefix(Self.maxAssets).map { $0 }
        self.currency = currency
        self.showsPortfolio = showsPortfolio
        self.hidesAmounts = hidesAmounts
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TickerOptions()
        // Unbrauchbare Einträge werden übersprungen, die übrigen bleiben.
        let assets = ((try? c.decodeIfPresent([Lossy<TickerAsset>].self, forKey: .assets)) ?? nil)?
            .compactMap(\.value) ?? d.assets
        self.init(
            style: c.tolerant(.style, d.style), assets: assets, currency: c.tolerant(.currency, d.currency),
            showsPortfolio: c.tolerant(.showsPortfolio, d.showsPortfolio),
            hidesAmounts: c.tolerant(.hidesAmounts, d.hidesAmounts)
        )
    }

    public var isFull: Bool { assets.count >= Self.maxAssets }

    /// Fügt hinten an. `false` bei Doppeltem oder voller Liste.
    @discardableResult
    public mutating func add(_ asset: TickerAsset) -> Bool {
        guard !isFull, !assets.contains(where: { $0.id == asset.id }) else { return false }
        assets.append(asset)
        return true
    }

    public mutating func remove(_ asset: TickerAsset) {
        assets.removeAll { $0.id == asset.id }
    }

    /// Verschiebt um `offset` Plätze (negativ nach oben), begrenzt auf die Liste.
    public mutating func move(_ asset: TickerAsset, by offset: Int) {
        guard let index = assets.firstIndex(where: { $0.id == asset.id }) else { return }
        let target = min(max(index + offset, 0), assets.count - 1)
        guard target != index else { return }
        assets.insert(assets.remove(at: index), at: target)
    }
}

// MARK: - Kurse

public enum TickerSource: String, Codable, Sendable {
    case kraken, yahoo
}

/// Eine Kerze des Verlaufs.
public struct TickerPoint: Codable, Equatable, Sendable {
    public var low: Double
    public var high: Double
    public var close: Double

    public init(low: Double, high: Double, close: Double) {
        self.low = low
        self.high = high
        self.close = close
    }

    /// Genau höchstens `count` Kerzen: Nachbarn werden zusammengefasst (Tief und Hoch der Gruppe,
    /// Schluss der letzten).
    public static func condensed(_ points: [TickerPoint], count: Int) -> [TickerPoint] {
        guard count > 0, points.count > count else { return count > 0 ? points : [] }
        return (0..<count).map { index in
            let bucket = points[(index * points.count / count)..<((index + 1) * points.count / count)]
            return TickerPoint(
                low: bucket.map(\.low).min() ?? 0, high: bucket.map(\.high).max() ?? 0,
                close: bucket.last?.close ?? 0
            )
        }
    }
}

public struct TickerQuote: Codable, Equatable, Sendable {
    public var price: Double
    /// Währung von `price`, etwa „EUR“.
    public var currency: String
    /// Womit die Tagesänderung verglichen wird: bei Aktien der Schlusskurs des Vortags, bei Krypto
    /// der Kurs um 0 Uhr UTC.
    public var previous: Double?
    public var history: [TickerPoint]
    /// Wann der Kurs an der Börse galt.
    public var marketTime: Date?
    /// Wann er abgerufen wurde.
    public var fetched: Date
    public var source: TickerSource
    /// Aus einer anderen Währung umgerechnet.
    public var isConverted: Bool

    public init(
        price: Double, currency: String, previous: Double? = nil, history: [TickerPoint] = [],
        marketTime: Date? = nil, fetched: Date, source: TickerSource, isConverted: Bool = false
    ) {
        self.price = price
        self.currency = currency
        self.previous = previous
        self.history = history
        self.marketTime = marketTime
        self.fetched = fetched
        self.source = source
        self.isConverted = isConverted
    }

    /// Absolute Änderung zum Vergleichswert.
    public var change: Double? { previous.map { price - $0 } }

    /// Änderung als Bruchteil (0,01 = 1 %).
    public var changeFraction: Double? {
        guard let previous, previous != 0 else { return nil }
        return (price - previous) / previous
    }

    /// So lange gilt ein Abruf als frisch.
    public var lifetime: TimeInterval { TickerSchedule.interval(for: source) }
    /// Ab diesem Alter zeigt das Widget, von wann die Daten sind.
    public static let staleAfter: TimeInterval = 5 * 60
    /// Ältere Abrufe werden nicht aufgehoben.
    public static let cacheAge: TimeInterval = 24 * 60 * 60

    public func needsRefresh(now: Date) -> Bool {
        abs(now.timeIntervalSince(fetched)) >= lifetime
    }

    public func isStale(now: Date) -> Bool { now.timeIntervalSince(fetched) >= Self.staleAfter }

    public static func cacheable(_ quotes: [String: TickerQuote], now: Date) -> [String: TickerQuote] {
        quotes.filter { abs(now.timeIntervalSince($0.value.fetched)) < cacheAge }
    }
}

public enum TickerError: Error, Equatable, Sendable {
    /// Das Symbol kennt der Anbieter nicht.
    case notFound
    case rateLimited
    case unavailable
    case invalidResponse
}

/// Wann wieder gefragt werden darf.
public enum TickerSchedule {
    public static let cryptoInterval: TimeInterval = 60
    public static let stockInterval: TimeInterval = 120
    public static let currencyInterval: TimeInterval = 120
    public static let historyInterval: TimeInterval = 15 * 60
    public static let portfolioInterval: TimeInterval = 5 * 60
    public static let retryDelay: TimeInterval = 60
    public static let unavailableDelay: TimeInterval = 5 * 60
    /// Bei „zu viele Anfragen“.
    public static let rateLimitedDelay: TimeInterval = 15 * 60

    public static func interval(for source: TickerSource) -> TimeInterval {
        switch source {
        case .kraken: cryptoInterval
        case .yahoo: stockInterval
        }
    }

    public static func delay(after error: any Error) -> TimeInterval {
        switch error as? TickerError {
        case .rateLimited: rateLimitedDelay
        case .unavailable: unavailableDelay
        default: retryDelay
        }
    }

    /// Nach 429 beim Depot gilt dasselbe.
    public static func delay(after error: KrakenError) -> TimeInterval {
        switch error {
        case .rateLimited: rateLimitedDelay
        case .unavailable: unavailableDelay
        default: rateLimitedDelay
        }
    }

    public static func shouldFetch(
        isRunning: Bool, fetched: Date?, interval: TimeInterval, retryAfter: Date?, now: Date
    ) -> Bool {
        guard !isRunning else { return false }
        if let fetched, abs(now.timeIntervalSince(fetched)) < interval { return false }
        guard let retryAfter else { return true }
        // Nach dem Zurückstellen der Uhr läge der Termin sonst beliebig weit in der Zukunft.
        return now >= retryAfter || retryAfter.timeIntervalSince(now) > rateLimitedDelay
    }
}

extension Signal {
    /// Der Kurs ist veraltet oder ließ sich zuletzt nicht erneuern.
    public static func ticker(_ quote: TickerQuote, failed: Bool, now: Date) -> Bool {
        failed || quote.isStale(now: now)
    }
}

// MARK: - Umrechnung

public enum TickerConversion {
    /// Das Yahoo-Devisenpaar, etwa „USDEUR=X“; `nil` ohne Unterschied.
    public static func symbol(from: String, to: String) -> String? {
        let (a, b) = (from.uppercased(), to.uppercased())
        guard a != b, a.wholeMatch(of: /[A-Z]{3}/) != nil, b.wholeMatch(of: /[A-Z]{3}/) != nil else { return nil }
        return "\(a)\(b)=X"
    }

    /// Rechnet in die Zielwährung um. Fehlt der Kurs, bleibt die Originalwährung stehen (zu
    /// erkennen an `currency`).
    public static func apply(_ quote: TickerQuote, to target: TickerCurrency, rate: Double?) -> TickerQuote {
        guard quote.currency.uppercased() != target.code else { return quote }
        guard let rate, rate.isFinite, rate > 0 else { return quote }
        var result = quote
        result.price *= rate
        result.previous = quote.previous.map { $0 * rate }
        result.history = quote.history.map {
            TickerPoint(low: $0.low * rate, high: $0.high * rate, close: $0.close * rate)
        }
        result.currency = target.code
        result.isConverted = true
        return result
    }
}

// MARK: - Anzeige

public enum TickerFormat {
    /// Das Zeichen statt eines verborgenen Betrags.
    public static let mask = "••••"

    /// Je kleiner der Kurs, desto mehr Nachkommastellen.
    public static func decimals(for value: Double) -> Int {
        let size = abs(value)
        if size >= 10_000 { return 0 }
        if size >= 1 { return 2 }
        if size >= 0.01 { return 4 }
        return 6
    }

    public static func price(
        _ value: Double, currency: String, locale: Locale = .current, hidden: Bool = false
    ) -> String {
        guard !hidden else { return mask }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = currency
        let digits = decimals(for: value)
        formatter.minimumFractionDigits = digits
        formatter.maximumFractionDigits = digits
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// Mit Vorzeichen, etwa „+1,23 %“; 0 ohne Vorzeichen.
    public static func percent(_ fraction: Double, signed: Bool = true, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.locale = locale
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let isZero = (fraction * 10_000).rounded() == 0
        if signed, !isZero { formatter.positivePrefix = formatter.plusSign }
        return formatter.string(from: NSNumber(value: isZero ? 0 : fraction)) ?? ""
    }

    /// ▲, ▼ oder ein Strich bei keiner Änderung.
    public static func arrow(_ fraction: Double?) -> String {
        guard let fraction, (fraction * 10_000).rounded() != 0 else { return "–" }
        return fraction > 0 ? "▲" : "▼"
    }
}
