import CryptoKit
import Foundation

// Das eigene Kraken-Depot. Es gibt genau einen privaten Aufruf: `POST /0/private/Balance`.
// Order, Auszahlungen und alles andere sind nicht vorgesehen.

/// Schlüssel und Secret einer Kraken-API. Der Schlüssel braucht nur das Recht „Query Funds“.
public struct KrakenCredentials: Equatable, Sendable {
    public let key: String
    public let secret: String

    /// Prüft Form und Lesbarkeit: Das Secret muss Base64 sein.
    public init?(key: String, secret: String) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.wholeMatch(of: /[A-Za-z0-9+\/=_\-]{16,128}/) != nil,
              let decoded = Data(base64Encoded: secret), decoded.count >= 16
        else { return nil }
        self.key = key
        self.secret = secret
    }

    /// Beides in einem Text für den Schlüsselbund.
    public var encoded: String { key + "\n" + secret }

    public init?(encoded: String) {
        let parts = encoded.split(separator: "\n", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        self.init(key: String(parts[0]), secret: String(parts[1]))
    }
}

enum KrakenSignature {
    /// HMAC-SHA512 (mit dem Base64-decodierten Secret) über Pfad + SHA256(Nonce + Body), als Base64.
    static func sign(path: String, nonce: UInt64, body: String, secret: String) -> String? {
        guard let key = Data(base64Encoded: secret) else { return nil }
        var message = Data(path.utf8)
        message.append(Data(SHA256.hash(data: Data(String(nonce).utf8) + Data(body.utf8))))
        let mac = HMAC<SHA512>.authenticationCode(for: message, using: SymmetricKey(data: key))
        return Data(mac).base64EncodedString()
    }
}

public enum KrakenError: Error, Equatable, Sendable {
    /// Schlüssel oder Signatur werden nicht angenommen.
    case invalidKey
    /// Dem Schlüssel fehlt das Recht „Query Funds“.
    case permissionDenied
    /// Die Nonce war nicht höher als die zuletzt gesehene: Der Schlüssel wird noch anderswo benutzt.
    case invalidNonce
    case rateLimited
    case unavailable
}

public enum KrakenPrivateAPI {
    public static let host = "api.kraken.com"
    /// Der einzige private Pfad.
    public static let balancePath = "/0/private/Balance"
    public static let timeout: TimeInterval = 15

    /// Die Abfrage der Bestände. Der Pfad ist fest; von außen lässt sich kein anderer wählen.
    public static func balanceRequest(credentials: KrakenCredentials, nonce: UInt64) -> URLRequest? {
        let body = "nonce=\(nonce)"
        guard let signature = KrakenSignature.sign(
            path: balancePath, nonce: nonce, body: body, secret: credentials.secret
        ) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = balancePath
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.httpBody = Data(body.utf8)
        request.setValue(credentials.key, forHTTPHeaderField: "API-Key")
        request.setValue(signature, forHTTPHeaderField: "API-Sign")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("DockyTicker/1.0", forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Ordnet die Fehlertexte von Kraken zu („EAPI:Invalid key“).
    public static func error(from messages: [String]) -> KrakenError? {
        guard let text = messages.first(where: { $0.hasPrefix("E") }) else { return nil }
        if text.contains("Invalid nonce") { return .invalidNonce }
        if text.contains("Permission denied") { return .permissionDenied }
        if text.contains("Invalid key") || text.contains("Invalid signature") { return .invalidKey }
        if text.contains("Rate limit") || text.contains("Too many requests") { return .rateLimited }
        return .unavailable
    }

    public static func error(forStatus status: Int) -> KrakenError? {
        switch status {
        case 200..<300: nil
        case 401, 403: .invalidKey
        case 429: .rateLimited
        default: .unavailable
        }
    }

    /// Bestände je Kraken-Name („XXBT“, „ZEUR“) als Zahl.
    public static func parseBalance(_ data: Data) throws -> [String: Double] {
        struct Response: Decodable {
            let error: [String]?
            let result: [String: String]?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw KrakenError.unavailable
        }
        if let error = error(from: response.error ?? []) { throw error }
        guard let result = response.result else { throw KrakenError.unavailable }
        return result.compactMapValues { Double($0) }.filter { $0.value.isFinite }
    }

    /// Nur Kraken, nur https; für Weiterleitungen gilt: nie.
    public static func isAllowed(_ url: URL) -> Bool {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "https", c.user == nil, c.password == nil, c.port == nil,
              c.host?.lowercased() == host
        else { return false }
        return c.path == balancePath && c.query == nil && c.fragment == nil
    }
}

/// Die Namen der Bestände bei Kraken.
public enum KrakenAssets {
    /// Unter dieser Menge gilt ein Bestand als Staub.
    public static let dust = 1e-8

    private static let prefixed: Set<String> = [
        "XXBT", "XETH", "XLTC", "XXLM", "XXMR", "XXRP", "XZEC", "XETC", "XXDG", "XMLN", "XREP",
        "ZEUR", "ZUSD", "ZGBP", "ZCAD", "ZJPY", "ZAUD",
    ]
    private static let suffixes = [".S", ".M", ".F", ".B", ".P"]

    /// „XXBT“ wird „XBT“, „ZEUR“ „EUR“, „ETH.S“ (Staking) „ETH“.
    public static func normalize(_ name: String) -> String {
        var name = name.uppercased()
        for suffix in suffixes where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
            break
        }
        return prefixed.contains(name) ? String(name.dropFirst()) : name
    }

    /// Was die Oberfläche zeigt: „BTC“ statt „XBT“, „DOGE“ statt „XDG“.
    public static func display(_ name: String) -> String {
        switch name {
        case "XBT": "BTC"
        case "XDG": "DOGE"
        default: name
        }
    }

    public static func isFiat(_ name: String) -> Bool {
        ["EUR", "USD", "GBP", "CAD", "JPY", "AUD", "CHF"].contains(name)
    }

    /// Fasst etwa „ETH“ und „ETH.S“ zusammen und lässt Staub und Negatives aus.
    public static func merged(_ raw: [String: Double]) -> [String: Double] {
        var result: [String: Double] = [:]
        for (name, amount) in raw { result[normalize(name), default: 0] += amount }
        return result.filter { $0.value >= dust }
    }
}

public struct KrakenPosition: Equatable, Sendable {
    /// Kraken-Name ohne Vor- und Endungen, etwa „XBT“.
    public let asset: String
    public let amount: Double
    /// In der Zielwährung; `nil` ohne Kurs.
    public let value: Double?
    /// Anteil am bewerteten Gesamtwert (0 bis 1).
    public let share: Double?

    public var name: String { KrakenAssets.display(asset) }
}

public struct KrakenValuation: Equatable, Sendable {
    public let currency: TickerCurrency
    /// Der größte Wert zuerst, Positionen ohne Kurs am Ende.
    public let positions: [KrakenPosition]
    /// Nur die Positionen mit Kurs.
    public let total: Double
    /// Mindestens eine Position hat keinen Kurs und fehlt in der Summe.
    public let isIncomplete: Bool
}

public enum KrakenPortfolio {
    /// - Parameters:
    ///   - balances: Bestände unter den Namen von Kraken.
    ///   - prices: Preis einer Einheit in der Zielwährung, je normalisiertem Namen.
    ///   - fx: Umrechnung von Fiat-Währungen in die Zielwährung („USD“: 0,92).
    public static func value(
        balances: [String: Double], prices: [String: Double], fx: [String: Double], currency: TickerCurrency
    ) -> KrakenValuation {
        let held = KrakenAssets.merged(balances)
        func unit(_ asset: String) -> Double? {
            if asset == currency.code { return 1 }
            let rate = KrakenAssets.isFiat(asset) ? fx[asset] : prices[asset]
            return rate.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        }
        var entries: [(asset: String, amount: Double, value: Double?)] = []
        for (asset, amount) in held {
            entries.append((asset, amount, unit(asset).map { $0 * amount }))
        }
        let total = entries.compactMap(\.value).reduce(0, +)
        let positions = entries
            .sorted {
                switch ($0.value, $1.value) {
                case let (a?, b?): a != b ? a > b : $0.asset < $1.asset
                case (_?, nil): true
                case (nil, _?): false
                case (nil, nil): $0.asset < $1.asset
                }
            }
            .map { entry in
                KrakenPosition(
                    asset: entry.asset, amount: entry.amount, value: entry.value,
                    share: entry.value.flatMap { total > 0 ? $0 / total : nil }
                )
            }
        return KrakenValuation(
            currency: currency, positions: positions, total: total,
            isIncomplete: positions.contains { $0.value == nil }
        )
    }
}
