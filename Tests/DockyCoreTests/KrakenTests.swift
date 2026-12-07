import Foundation
import Testing
@testable import DockyCore

// Der Beispielschlüssel aus der Kraken-Dokumentation (kein echter Zugang).
private let docSecret = "kQH5HW/8p1uGOVjbgWA7FunAmGO8lsSUXNsu3eow76sz84Q18fWxnyRzBHCd3pd5nE9qa99HAZtuZuj6F1huXg=="
private let docKey = "KRAKENEXAMPLEKEY0123456789"

@Suite struct KrakenSignatureTests {
    @Test func matchesOfficialTestVector() {
        let signature = KrakenSignature.sign(
            path: "/0/private/AddOrder", nonce: 1_616_492_376_594,
            body: "nonce=1616492376594&ordertype=limit&pair=XBTUSD&price=37500&type=buy&volume=1.25",
            secret: docSecret
        )
        #expect(signature == "4/dpxb3iT4tp/ZCVEwSnEsLxx0bqyhLpdfOpc6fn7OR8+UClSV5n9E6aSS8MPtnRfp32bAb0nmbRn6H8ndwLUQ==")
    }

    @Test func rejectsUndecodableSecret() {
        #expect(KrakenSignature.sign(path: "/x", nonce: 1, body: "nonce=1", secret: "***") == nil)
    }
}

@Suite struct KrakenRequestTests {
    private let credentials = KrakenCredentials(key: docKey, secret: docSecret)!

    @Test func balanceRequestIsTheOnlyPrivateCall() throws {
        let request = try #require(KrakenPrivateAPI.balanceRequest(credentials: credentials, nonce: 1_616_492_376_594))
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.kraken.com/0/private/Balance")
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == "nonce=1616492376594")
        #expect(request.value(forHTTPHeaderField: "API-Key") == docKey)
        #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("application/x-www-form-urlencoded") == true)
        let expected = KrakenSignature.sign(
            path: "/0/private/Balance", nonce: 1_616_492_376_594, body: "nonce=1616492376594", secret: docSecret
        )
        #expect(request.value(forHTTPHeaderField: "API-Sign") == expected)
        #expect(KrakenPrivateAPI.isAllowed(try #require(request.url)))
        #expect(!KrakenPrivateAPI.isAllowed(URL(string: "https://api.kraken.com/0/private/AddOrder")!))
        #expect(!KrakenPrivateAPI.isAllowed(URL(string: "https://api.kraken.com/0/private/Balance?x=1")!))
        #expect(!KrakenPrivateAPI.isAllowed(URL(string: "https://api.kraken.com/0/private/Balance#x")!))
        #expect(!KrakenPrivateAPI.isAllowed(URL(string: "http://api.kraken.com/0/private/Balance")!))
    }

    @Test func noSecretInRequestParts() throws {
        let request = try #require(KrakenPrivateAPI.balanceRequest(credentials: credentials, nonce: 5))
        #expect(!request.url!.absoluteString.contains(docSecret))
        #expect(!String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains(docSecret))
    }

    @Test func errorMapping() {
        func map(_ text: String) -> KrakenError? { KrakenPrivateAPI.error(from: [text]) }
        #expect(map("EAPI:Invalid key") == .invalidKey)
        #expect(map("EAPI:Invalid signature") == .invalidKey)
        #expect(map("EGeneral:Permission denied") == .permissionDenied)
        #expect(map("EAPI:Invalid nonce") == .invalidNonce)
        #expect(map("EAPI:Rate limit exceeded") == .rateLimited)
        #expect(map("EService:Unavailable") == .unavailable)
        #expect(KrakenPrivateAPI.error(from: []) == nil)
        #expect(KrakenPrivateAPI.error(from: ["WGeneral:Hint"]) == nil)
        #expect(KrakenPrivateAPI.error(forStatus: 200) == nil)
        #expect(KrakenPrivateAPI.error(forStatus: 403) == .invalidKey)
        #expect(KrakenPrivateAPI.error(forStatus: 429) == .rateLimited)
        #expect(KrakenPrivateAPI.error(forStatus: 502) == .unavailable)
    }

    @Test func parsesBalances() throws {
        let json = #"{"error":[],"result":{"XXBT":"0.5000000000","ZEUR":"100.12","ETH.S":"2","BAD":"x"}}"#
        let balances = try KrakenPrivateAPI.parseBalance(Data(json.utf8))
        #expect(balances == ["XXBT": 0.5, "ZEUR": 100.12, "ETH.S": 2])
        #expect(throws: KrakenError.permissionDenied) {
            try KrakenPrivateAPI.parseBalance(Data(#"{"error":["EGeneral:Permission denied"]}"#.utf8))
        }
        #expect(throws: KrakenError.unavailable) { try KrakenPrivateAPI.parseBalance(Data("x".utf8)) }
    }
}

@Suite struct KrakenCredentialsTests {
    @Test func roundTrip() throws {
        let credentials = try #require(KrakenCredentials(key: " \(docKey)\n", secret: docSecret))
        #expect(credentials.key == docKey)
        #expect(KrakenCredentials(encoded: credentials.encoded) == credentials)
    }

    @Test func rejectsInvalidInput() {
        #expect(KrakenCredentials(key: "", secret: docSecret) == nil)
        #expect(KrakenCredentials(key: "short", secret: docSecret) == nil)
        #expect(KrakenCredentials(key: docKey, secret: "") == nil)
        #expect(KrakenCredentials(key: docKey, secret: "not base64 !!") == nil)
        #expect(KrakenCredentials(key: "key with spaces and more chars", secret: docSecret) == nil)
        #expect(KrakenCredentials(encoded: "onlyone") == nil)
        #expect(KrakenCredentials(encoded: "a\nb\nc") == nil)
    }
}

@Suite struct KrakenAssetTests {
    @Test func normalizesNames() {
        #expect(KrakenAssets.normalize("XXBT") == "XBT")
        #expect(KrakenAssets.normalize("ZEUR") == "EUR")
        #expect(KrakenAssets.normalize("XBT.M") == "XBT")
        #expect(KrakenAssets.normalize("ETH.S") == "ETH")
        #expect(KrakenAssets.normalize("DOT.F") == "DOT")
        #expect(KrakenAssets.normalize("USDT") == "USDT")
        #expect(KrakenAssets.normalize("XTZ") == "XTZ")
        #expect(KrakenAssets.display("XBT") == "BTC")
        #expect(KrakenAssets.display("XDG") == "DOGE")
        #expect(KrakenAssets.display("ETH") == "ETH")
    }

    @Test func mergesAndDropsDust() {
        let merged = KrakenAssets.merged([
            "XETH": 1, "ETH.S": 2, "ZEUR": 10, "XXBT": 0.000000001, "SOL": 0, "ADA": -1,
        ])
        #expect(merged == ["ETH": 3, "EUR": 10])
    }
}

@Suite struct KrakenPortfolioTests {
    @Test func valuesWithPricesAndFx() {
        let valuation = KrakenPortfolio.value(
            balances: ["XXBT": 0.5, "ETH.S": 2, "ZEUR": 100, "ZUSD": 50],
            prices: ["XBT": 90_000, "ETH": 3_000], fx: ["USD": 0.9], currency: .eur
        )
        #expect(valuation.total == 45_000 + 6_000 + 100 + 45)
        #expect(!valuation.isIncomplete)
        #expect(valuation.positions.map(\.asset) == ["XBT", "ETH", "EUR", "USD"])
        #expect(valuation.positions.first?.name == "BTC")
        let shares = valuation.positions.compactMap(\.share).reduce(0, +)
        #expect(abs(shares - 1) < 1e-9)
    }

    @Test func missingPricesAreListedButNotSummed() {
        let valuation = KrakenPortfolio.value(
            balances: ["XXBT": 1, "FOO": 5, "BAR": 1], prices: ["XBT": 100], fx: [:], currency: .eur
        )
        #expect(valuation.total == 100)
        #expect(valuation.isIncomplete)
        #expect(valuation.positions.map(\.asset) == ["XBT", "BAR", "FOO"])
        #expect(valuation.positions.last?.value == nil)
        #expect(valuation.positions.last?.share == nil)
    }

    @Test func foreignFiatWithoutRateIsIncomplete() {
        let valuation = KrakenPortfolio.value(balances: ["ZUSD": 10], prices: [:], fx: [:], currency: .eur)
        #expect(valuation.total == 0)
        #expect(valuation.isIncomplete)
        let own = KrakenPortfolio.value(balances: ["ZEUR": 10], prices: [:], fx: [:], currency: .eur)
        #expect(own.total == 10)
    }
}
