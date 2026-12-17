import Foundation
import Testing
@testable import DockyCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let us = Locale(identifier: "en_US")
private let germany = Locale(identifier: "de_DE")

private func asset(_ kind: TickerAssetKind, _ symbol: String) -> TickerAsset {
    TickerAsset(kind: kind, symbol: symbol)!
}

@Suite struct TickerOptionsTests {
    @Test func btcBecomesXBTButIsShownAsBTC() {
        let btc = asset(.crypto, " btc ")
        #expect(btc.symbol == "XBT")
        #expect(btc.name == "BTC")
        #expect(asset(.crypto, "eth").name == "ETH")
        #expect(asset(.crypto, "doge").symbol == "XDG")
        #expect(asset(.crypto, "doge").name == "DOGE")
        #expect(asset(.stock, "sap.de").symbol == "SAP.DE")
    }

    @Test func rejectsInvalidSymbols() {
        #expect(TickerAsset(kind: .stock, symbol: "") == nil)
        #expect(TickerAsset(kind: .stock, symbol: "A/B") == nil)
        #expect(TickerAsset(kind: .stock, symbol: "../x") == nil)
        #expect(TickerAsset(kind: .stock, symbol: "AAPL?x=1") == nil)
        #expect(TickerAsset(kind: .crypto, symbol: "BT.C") == nil)
        #expect(TickerAsset(kind: .stock, symbol: "^GDAXI") != nil)
        #expect(TickerAsset(kind: .stock, symbol: "USDEUR=X") != nil)
    }

    @Test func limitDuplicatesAndOrder() {
        var options = TickerOptions()
        for number in 0..<20 {
            options.add(asset(.crypto, "AB\(number)"))
        }
        #expect(options.assets.count == TickerOptions.maxAssets)
        #expect(options.isFull)
        let extra = options.add(asset(.crypto, "ZZZ"))
        #expect(!extra)

        var small = TickerOptions(assets: [asset(.crypto, "ETH"), asset(.stock, "AAPL"), asset(.stock, "SAP.DE")])
        let duplicate = small.add(asset(.stock, "AAPL"))
        #expect(!duplicate)
        small.move(asset(.stock, "SAP.DE"), by: -1)
        #expect(small.assets.map(\.symbol) == ["ETH", "SAP.DE", "AAPL"])
        small.move(asset(.crypto, "ETH"), by: -5)
        #expect(small.assets.first?.symbol == "ETH")
        small.remove(asset(.crypto, "ETH"))
        #expect(small.assets.count == 2)
    }

    @Test func decodingIsTolerant() throws {
        let empty = try JSONDecoder().decode(TickerOptions.self, from: Data("{}".utf8))
        #expect(empty == TickerOptions())
        let json = """
        {"style":"huge","currency":"CHF","assets":[
        {"kind":"crypto","symbol":"btc"},{"kind":"stock","symbol":"a/b"},{"symbol":"SAP.DE"},"x"],
        "showsPortfolio":true}
        """
        let options = try JSONDecoder().decode(TickerOptions.self, from: Data(json.utf8))
        #expect(options.style == .wide)
        #expect(options.currency == .eur)
        #expect(options.assets.map(\.symbol) == ["XBT", "SAP.DE"])
        #expect(options.showsPortfolio)
        let round = try JSONDecoder().decode(TickerOptions.self, from: JSONEncoder().encode(options))
        #expect(round == options)
    }

    @Test func widgetBasics() {
        #expect(DockWidget.ticker(TickerOptions(style: .small)).widthFactor == WidgetWidth.square)
        #expect(DockWidget.ticker(TickerOptions(style: .wide)).widthFactor == WidgetWidth.wide)
        #expect(DockWidget.ticker(TickerOptions()).kind == .ticker)
        #expect(DockWidget.ticker(TickerOptions()).needsSetup)
        #expect(!DockWidget.ticker(TickerOptions(showsPortfolio: true)).needsSetup)
        #expect(!DockWidget.ticker(TickerOptions(assets: [asset(.stock, "AAPL")])).needsSetup)
    }
}

@Suite struct YahooChartTests {
    private let chart = """
    {"chart":{"result":[{"meta":{"currency":"USD","symbol":"AAPL","regularMarketPrice":231.4,
    "chartPreviousClose":228.9,"regularMarketTime":1799999000},
    "timestamp":[1,2,3,4],
    "indicators":{"quote":[{"high":[232,null,233,234],"low":[230,null,231,232],
    "close":[231,null,232,231.4]}]}}],"error":null}}
    """

    @Test func parsesQuoteAndSkipsNulls() throws {
        let quote = try YahooChartAPI.parse(Data(chart.utf8), fetched: now)
        #expect(quote.price == 231.4)
        #expect(quote.currency == "USD")
        #expect(quote.previous == 228.9)
        #expect(quote.history.count == 3)
        #expect(quote.history[0] == TickerPoint(low: 230, high: 232, close: 231))
        #expect(quote.marketTime == Date(timeIntervalSince1970: 1_799_999_000))
        #expect(quote.source == .yahoo)
        #expect(abs((quote.changeFraction ?? 0) - 0.01092) < 0.0001)
    }

    @Test func missingHighLowFallBackToClose() throws {
        let json = """
        {"chart":{"result":[{"meta":{"currency":"EUR"},"indicators":{"quote":[{"close":[10,12]}]}}],"error":null}}
        """
        let quote = try YahooChartAPI.parse(Data(json.utf8), fetched: now)
        #expect(quote.price == 12)
        #expect(quote.history.last == TickerPoint(low: 12, high: 12, close: 12))
    }

    @Test func errorMeansNotFound() {
        let json = """
        {"chart":{"result":null,"error":{"code":"Not Found","description":"No data found"}}}
        """
        #expect(throws: TickerError.notFound) { try YahooChartAPI.parse(Data(json.utf8), fetched: now) }
        #expect(throws: TickerError.invalidResponse) { try YahooChartAPI.parse(Data("[]".utf8), fetched: now) }
    }

    @Test func penceBecomePounds() throws {
        let json = """
        {"chart":{"result":[{"meta":{"currency":"GBp","regularMarketPrice":1250,"chartPreviousClose":1200},
        "indicators":{"quote":[{"high":[1260],"low":[1240],"close":[1250]}]}}],"error":null}}
        """
        let quote = try YahooChartAPI.parse(Data(json.utf8), fetched: now)
        #expect(quote.currency == "GBP")
        #expect(quote.price == 12.5)
        #expect(quote.previous == 12)
        #expect(quote.history.first?.high == 12.6)
    }

    @Test(arguments: [("ZAc", "ZAR"), ("ILA", "ILS")])
    func otherSubunitsAreConverted(quoted: String, whole: String) throws {
        let json = """
        {"chart":{"result":[{"meta":{"currency":"\(quoted)","regularMarketPrice":1250,"chartPreviousClose":1200}}],"error":null}}
        """
        let quote = try YahooChartAPI.parse(Data(json.utf8), fetched: now)
        #expect(quote.currency == whole)
        #expect(quote.price == 12.5)
        #expect(quote.previous == 12)
    }

    @Test func urlBuildingAndAllowList() throws {
        let url = try #require(YahooChartAPI.url(symbol: "SAP.DE"))
        #expect(url.absoluteString == "https://query1.finance.yahoo.com/v8/finance/chart/SAP.DE?range=1d&interval=5m")
        let index = try #require(YahooChartAPI.url(symbol: "^GDAXI", host: "query2.finance.yahoo.com"))
        #expect(index.absoluteString.contains("/chart/%5EGDAXI?"))
        #expect(YahooChartAPI.url(symbol: "A/B") == nil)
        #expect(YahooChartAPI.url(symbol: "AAPL", host: "evil.example.com") == nil)
        let ok = "https://query2.finance.yahoo.com/v8/finance/chart/AAPL"
        #expect(YahooChartAPI.isAllowed(URL(string: ok)!))
        for bad in [
            "http://query1.finance.yahoo.com/v8/finance/chart/AAPL",
            "https://query1.finance.yahoo.com:8443/v8/finance/chart/AAPL",
            "https://user:pw@query1.finance.yahoo.com/v8/finance/chart/AAPL",
            "https://finance.yahoo.com/v8/finance/chart/AAPL",
            "https://query1.finance.yahoo.com.evil.com/v8/finance/chart/AAPL",
            "https://query1.finance.yahoo.com/v7/finance/quote",
        ] {
            #expect(!YahooChartAPI.isAllowed(URL(string: bad)!), Comment(rawValue: bad))
        }
    }

    @Test func fallsBackToSecondHostButNotOnNotFound() async throws {
        let calls = Calls()
        let api = YahooChartAPI { url, _ in
            await calls.add(url.host() ?? "")
            if url.host() == "query1.finance.yahoo.com" { return (Data(), 500) }
            return (Data("""
            {"chart":{"result":[{"meta":{"currency":"USD","regularMarketPrice":1},"indicators":{"quote":[{"close":[1]}]}}],"error":null}}
            """.utf8), 200)
        }
        let quote = try await api.quote(symbol: "AAPL", now: now)
        #expect(quote.price == 1)
        #expect(await calls.hosts == ["query1.finance.yahoo.com", "query2.finance.yahoo.com"])

        let missing = Calls()
        let none = YahooChartAPI { url, _ in
            await missing.add(url.host() ?? "")
            return (Data(), 404)
        }
        await #expect(throws: TickerError.notFound) { try await none.quote(symbol: "NOPE", now: now) }
        #expect(await missing.hosts.count == 1)
    }
}

private actor Calls {
    var hosts: [String] = []
    func add(_ host: String) { hosts.append(host) }
}

@Suite struct KrakenPublicTests {
    private let ticker = """
    {"error":[],"result":{"XXBTZEUR":{"a":["95214.0","1","1.000"],"c":["95213.40000","0.0003"],"o":"93480.10000"},
    "XETHZEUR":{"c":["3184.50","0.1"],"o":"3221.10"},"SOLEUR":{"c":["null"],"o":"1"}}}
    """

    @Test func mapsResponseKeysToRequestedPairs() throws {
        let quotes = try KrakenPublicAPI.parseTicker(
            Data(ticker.utf8), pairs: ["XBTEUR", "ETHEUR", "SOLEUR"], fetched: now, currency: .eur
        )
        #expect(Set(quotes.keys) == ["XBTEUR", "ETHEUR"])
        let btc = try #require(quotes["XBTEUR"])
        #expect(btc.price == 95_213.4)
        #expect(btc.previous == 93_480.1)
        #expect(btc.currency == "EUR")
        #expect(btc.source == .kraken)
        #expect(btc.history.isEmpty)
    }

    @Test func errorsAreEvaluated() {
        func parse(_ error: String) throws {
            _ = try KrakenPublicAPI.parseTicker(
                Data(#"{"error":["\#(error)"]}"#.utf8), pairs: ["XBTEUR"], fetched: now, currency: .eur
            )
        }
        #expect(throws: TickerError.notFound) { try parse("EQuery:Unknown asset pair") }
        #expect(throws: TickerError.rateLimited) { try parse("EAPI:Rate limit exceeded") }
        #expect(throws: TickerError.unavailable) { try parse("EService:Unavailable") }
        #expect(throws: TickerError.invalidResponse) {
            _ = try KrakenPublicAPI.parseTicker(Data("x".utf8), pairs: [], fetched: now, currency: .eur)
        }
    }

    @Test func parsesCandles() throws {
        let json = """
        {"error":[],"result":{"XXBTZEUR":[[1700000000,"10","12","9","11","10.5","1.0",5],
        [1700000900,"11","13","10","12.5","11","1.0",5],[1,"x"]],"last":1700000900}}
        """
        let points = try KrakenPublicAPI.parseOHLC(Data(json.utf8), pair: "XBTEUR")
        #expect(points == [
            TickerPoint(low: 9, high: 12, close: 11), TickerPoint(low: 10, high: 13, close: 12.5),
        ])
    }

    @Test func candlesWithOddElementsTerminate() throws {
        let json = """
        {"error":[],"result":{"XXBTZEUR":[[1,"10",true,{"a":1},[2],null,"x"],[1,"10","12","9","11"]]}}
        """
        let points = try KrakenPublicAPI.parseOHLC(Data(json.utf8), pair: "XBTEUR")
        #expect(points == [TickerPoint(low: 9, high: 12, close: 11)])
    }

    @Test func urlsAndAllowList() throws {
        let url = try #require(KrakenPublicAPI.tickerURL(pairs: ["XBTEUR", "ETHEUR"]))
        #expect(url.absoluteString == "https://api.kraken.com/0/public/Ticker?pair=XBTEUR,ETHEUR")
        let ohlc = try #require(KrakenPublicAPI.ohlcURL(pair: "XBTEUR"))
        #expect(ohlc.absoluteString == "https://api.kraken.com/0/public/OHLC?pair=XBTEUR&interval=15")
        for bad in [
            "http://api.kraken.com/0/public/Ticker",
            "https://api.kraken.com:444/0/public/Ticker",
            "https://u:p@api.kraken.com/0/public/Ticker",
            "https://kraken.com/0/public/Ticker",
            "https://api.kraken.com.evil.com/0/public/Ticker",
            "https://api.kraken.com/0/private/Balance",
        ] {
            #expect(!KrakenPublicAPI.isAllowed(URL(string: bad)!), Comment(rawValue: bad))
        }
    }

    @Test func fallsBackToSingleCallsForUnknownPairs() async throws {
        let urls = Calls()
        let api = KrakenPublicAPI { url, _ in
            await urls.add(url.absoluteString)
            let query = url.query() ?? ""
            if query.contains(",") { return (Data(#"{"error":["EQuery:Unknown asset pair"]}"#.utf8), 200) }
            if query.contains("NOPEEUR") { return (Data(#"{"error":["EQuery:Unknown asset pair"]}"#.utf8), 200) }
            return (Data(#"{"error":[],"result":{"XXBTZEUR":{"c":["10","1"],"o":"9"}}}"#.utf8), 200)
        }
        let found = try await api.prices(bases: ["XBT", "NOPE"], currency: .eur, now: now)
        #expect(Set(found.keys) == ["XBT"])
        #expect(await urls.hosts.count == 3)
    }

    @Test func singleUnknownPairIsMissingInsteadOfFailing() async throws {
        let api = KrakenPublicAPI { _, _ in (Data(#"{"error":["EQuery:Unknown asset pair"]}"#.utf8), 200) }
        #expect(try await api.prices(bases: ["NOPE"], currency: .eur, now: now).isEmpty)
    }

    @Test func errorsDuringSingleCallsAreNotMistakenForUnknownPairs() async {
        let api = KrakenPublicAPI { url, _ in
            if url.query()?.contains(",") == true {
                return (Data(#"{"error":["EQuery:Unknown asset pair"]}"#.utf8), 200)
            }
            return (Data(), 429)
        }
        await #expect(throws: TickerError.rateLimited) {
            try await api.prices(bases: ["XBT", "NOPE"], currency: .eur, now: now)
        }
    }
}

@Suite struct TickerConversionTests {
    private let quote = TickerQuote(
        price: 200, currency: "USD", previous: 190,
        history: [TickerPoint(low: 100, high: 300, close: 200)], fetched: now, source: .yahoo
    )

    @Test func fxSymbol() {
        #expect(TickerConversion.symbol(from: "USD", to: "EUR") == "USDEUR=X")
        #expect(TickerConversion.symbol(from: "eur", to: "EUR") == nil)
        #expect(TickerConversion.symbol(from: "GB", to: "EUR") == nil)
    }

    @Test func convertsEverything() {
        let converted = TickerConversion.apply(quote, to: .eur, rate: 0.5)
        #expect(converted.price == 100)
        #expect(converted.previous == 95)
        #expect(converted.history == [TickerPoint(low: 50, high: 150, close: 100)])
        #expect(converted.currency == "EUR")
        #expect(converted.isConverted)
        #expect(converted.changeFraction == quote.changeFraction)
    }

    @Test func keepsOriginalCurrencyWithoutRate() {
        for rate in [nil, 0, -1, Double.nan] as [Double?] {
            let result = TickerConversion.apply(quote, to: .eur, rate: rate)
            #expect(result == quote)
            #expect(!result.isConverted)
        }
        #expect(TickerConversion.apply(quote, to: .usd, rate: 0.5) == quote)
    }
}

@Suite struct TickerFormatTests {
    @Test func decimalsFollowMagnitude() {
        #expect(TickerFormat.decimals(for: 95_213) == 0)
        #expect(TickerFormat.decimals(for: 231.4) == 2)
        #expect(TickerFormat.decimals(for: 0.5) == 4)
        #expect(TickerFormat.decimals(for: 0.0004) == 6)
        #expect(TickerFormat.decimals(for: -20_000) == 0)
    }

    @Test func prices() {
        #expect(TickerFormat.price(231.4, currency: "USD", locale: us) == "$231.40")
        #expect(TickerFormat.price(95_213.4, currency: "EUR", locale: us) == "€95,213")
        #expect(TickerFormat.price(1, currency: "EUR", locale: germany).contains("1,00"))
        #expect(TickerFormat.price(5, currency: "EUR", hidden: true) == "••••")
    }

    @Test func percentHasSign() {
        #expect(TickerFormat.percent(0.0123, locale: us) == "+1.23%")
        #expect(TickerFormat.percent(-0.0123, locale: us) == "-1.23%")
        #expect(TickerFormat.percent(0.00001, locale: us) == "0.00%")
        #expect(TickerFormat.percent(0.25, signed: false, locale: us) == "25.00%")
        #expect(TickerFormat.arrow(0.01) == "▲")
        #expect(TickerFormat.arrow(-0.01) == "▼")
        #expect(TickerFormat.arrow(0) == "–")
        #expect(TickerFormat.arrow(nil) == "–")
    }

    @Test func condensing() {
        let points = (0..<10).map { TickerPoint(low: Double($0), high: Double($0) + 1, close: Double($0) + 0.5) }
        let few = TickerPoint.condensed(points, count: 2)
        #expect(few == [TickerPoint(low: 0, high: 5, close: 4.5), TickerPoint(low: 5, high: 10, close: 9.5)])
        #expect(TickerPoint.condensed(points, count: 20) == points)
        #expect(TickerPoint.condensed(points, count: 0).isEmpty)
    }
}

@Suite struct TickerScheduleTests {
    private let quote = TickerQuote(price: 1, currency: "EUR", fetched: now, source: .kraken)

    @Test func intervals() {
        #expect(TickerSchedule.interval(for: .kraken) == 60)
        #expect(TickerSchedule.interval(for: .yahoo) == 120)
        #expect(TickerSchedule.currencyInterval == 120)
        #expect(TickerSchedule.historyInterval == 900)
        #expect(TickerSchedule.portfolioInterval == 300)
    }

    @Test func fetchOnlyWhenDue() {
        func should(running: Bool = false, fetched: Date?, retry: Date? = nil, at offset: TimeInterval) -> Bool {
            TickerSchedule.shouldFetch(
                isRunning: running, fetched: fetched, interval: 60, retryAfter: retry, now: now + offset
            )
        }
        #expect(should(fetched: nil, at: 0))
        #expect(!should(fetched: now, at: 30))
        #expect(should(fetched: now, at: 60))
        #expect(!should(running: true, fetched: nil, at: 0))
        #expect(!should(fetched: nil, retry: now + 60, at: 10))
        #expect(should(fetched: nil, retry: now + 60, at: 61))
        // Uhr zurückgestellt: Der Termin läge sonst viel zu weit weg.
        #expect(should(fetched: nil, retry: now + 100_000, at: 0))
        #expect(should(fetched: now + 1000, at: 0))
    }

    @Test func pausesAfterErrors() {
        #expect(TickerSchedule.delay(after: TickerError.unavailable) == 300)
        #expect(TickerSchedule.delay(after: TickerError.rateLimited) == 900)
        #expect(TickerSchedule.delay(after: URLError(.notConnectedToInternet)) == 60)
        #expect(TickerSchedule.delay(after: KrakenError.rateLimited) == 900)
    }

    @Test func refreshAndStaleness() {
        #expect(!quote.needsRefresh(now: now + 59))
        #expect(quote.needsRefresh(now: now + 60))
        #expect(!quote.isStale(now: now + 299))
        #expect(quote.isStale(now: now + 300))
        var yahoo = quote
        yahoo.source = .yahoo
        #expect(!yahoo.needsRefresh(now: now + 100))
        #expect(yahoo.needsRefresh(now: now + 120))
    }

    @Test func signalOnlyWhenStaleOrFailed() {
        #expect(!Signal.ticker(quote, failed: false, now: now + 10))
        #expect(Signal.ticker(quote, failed: true, now: now + 10))
        #expect(Signal.ticker(quote, failed: false, now: now + 600))
    }

    @Test func cacheDropsOldQuotes() {
        let old = TickerQuote(price: 1, currency: "EUR", fetched: now - 90_000, source: .yahoo)
        let kept = TickerQuote.cacheable(["a": quote, "b": old], now: now)
        #expect(Set(kept.keys) == ["a"])
    }
}
