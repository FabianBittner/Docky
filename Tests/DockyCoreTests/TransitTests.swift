import Foundation
import Testing
@testable import DockyCore

/// Gespeicherte Antworten des Dienstes. Sie liegen neben dem Test-Target, damit das Paket
/// keine Ressourcen braucht.
private func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/\(name).json"))
}

private func utc(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func departure(
    _ trip: String, line: String = "M4", direction: String = "Hackescher Markt",
    in seconds: TimeInterval, delay: Int? = nil, cancelled: Bool = false
) -> TransitDeparture {
    let planned = now + seconds - Double(delay ?? 0)
    return TransitDeparture(
        tripId: trip, line: line, product: .tram, direction: direction, planned: planned,
        expected: cancelled ? nil : now + seconds, delaySeconds: delay, isCancelled: cancelled
    )
}

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URL] = []
    var urls: [URL] { lock.withLock { stored } }
    private var storedTimeouts: [TimeInterval] = []
    var timeouts: [TimeInterval] { lock.withLock { storedTimeouts } }
    func add(_ url: URL, timeout: TimeInterval = 0) {
        lock.withLock {
            stored.append(url)
            storedTimeouts.append(timeout)
        }
    }
}

private let stop = TransitStop(id: "900100003", name: "S+U Alexanderplatz Bhf", place: "Berlin")

struct TransitTests {
    // MARK: - Parsing

    @Test func searchResponseIsParsed() throws {
        let stops = try VBBTransportRest.stops(from: fixture("vbb-locations"))
        #expect(stops.count == 3)
        #expect(stops[0] == stop)
        #expect(stops[2].name == "U Alexanderplatz [Tram]")
        #expect(stops[2].place == "Berlin")
    }

    @Test func emptyAndForeignSearchResultsAreIgnored() throws {
        #expect(try VBBTransportRest.stops(from: Data("[]".utf8)).isEmpty)
        let mixed = #"[{"type":"location","id":"1","name":"Adresse"},{"type":"stop"},{"type":"stop","id":"2","name":"Ohne Ort"}]"#
        #expect(try VBBTransportRest.stops(from: Data(mixed.utf8)) == [TransitStop(id: "2", name: "Ohne Ort")])
    }

    @Test func departuresAreParsed() throws {
        let board = try VBBTransportRest.board(from: fixture("vbb-departures"), fetched: now)
        #expect(board.fetched == now)
        #expect(board.departures.count == 9)

        let late = try #require(board.departures.first { $0.line == "M5" })
        #expect(late.product == .tram)
        #expect(late.direction == "U Turmstr.")
        let expected1 = try utc("2026-11-29T22:44:00Z")
        #expect(late.planned == expected1)
        let expected2 = try utc("2026-11-29T22:47:00Z")
        #expect(late.expected == expected2)
        #expect(late.delaySeconds == 180)
        #expect(late.delayMinutes == 3)
        #expect(late.platform == "Pos. 4")
        #expect(!late.isCancelled)

        let early = try #require(board.departures.first { $0.line == "245" })
        #expect(early.delaySeconds == -120)
        #expect(early.delayMinutes == nil)

        let unknownDelay = try #require(board.departures.first { $0.line == "120" })
        #expect(unknownDelay.delaySeconds == nil)
    }

    @Test func cancelledDeparturesHaveNoExpectedTime() throws {
        let board = try VBBTransportRest.board(from: fixture("vbb-departures"), fetched: now)
        let cancelled = try #require(board.departures.first { $0.isCancelled })
        #expect(cancelled.line == "147")
        #expect(cancelled.expected == nil)
        let expected3 = try utc("2026-11-29T23:01:00Z")
        #expect(cancelled.time == expected3)
        // Ohne `platform` zählt der geplante Steig.
        #expect(cancelled.platform == "Pos. 6")
    }

    @Test func brokenDeparturesAreSkipped() throws {
        let json = """
        {"departures":[
          {"tripId":"a","line":{"name":"U5","product":"hyperloop"},"direction":null,
           "when":null,"plannedWhen":"2026-11-29T23:47:00+01:00","cancelled":true},
          {"tripId":"b","when":"2026-11-29T23:47:00+01:00","plannedWhen":"2026-11-29T23:47:00+01:00"},
          {"tripId":"c","line":{"name":"U8"},"when":null,"plannedWhen":null},
          {"tripId":"d","line":{"name":"U8"},"when":"bald","plannedWhen":"später"},
          "Unsinn",
          {"tripId":"e","line":{"name":"U2"},"when":"2026-11-29T23:49:00+01:00","plannedWhen":null}
        ]}
        """
        let departures = try VBBTransportRest.board(from: Data(json.utf8), fetched: now).departures
        #expect(departures.map(\.tripId) == ["a", "e"])
        #expect(departures[0].product == .unknown)
        #expect(departures[0].direction == "")
        #expect(departures[1].planned == departures[1].expected)
    }

    @Test func unreadableResponsesThrow() {
        for text in ["", "{}", "<html>", #"{"message":"x"}"#] {
            #expect(throws: TransitError.invalidResponse) {
                try VBBTransportRest.board(from: Data(text.utf8), fetched: now)
            }
            #expect(throws: TransitError.invalidResponse) {
                try VBBTransportRest.stops(from: Data(text.utf8))
            }
        }
    }

    // MARK: - Provider

    @Test func departuresRequestContainsStopAndDuration() async throws {
        let log = RequestLog()
        let data = try fixture("vbb-departures")
        let provider = VBBTransportRest { url, _ in
            log.add(url)
            return (data, 200)
        }
        let board = try await provider.departures(stop: stop, now: now)
        #expect(board.departures.count == 9)
        let url = try #require(log.urls.first)
        #expect(log.urls.count == 1)
        #expect(url.absoluteString
            == "https://v6.bvg.transport.rest/stops/900100003/departures?duration=90&results=600&remarks=false")
    }

    @Test func searchQueryIsEncoded() async throws {
        let log = RequestLog()
        let provider = VBBTransportRest { url, _ in
            log.add(url)
            return (Data("[]".utf8), 200)
        }
        _ = try await provider.searchStops("S+U Möckernbrücke & Co")
        let url = try #require(log.urls.first).absoluteString
        #expect(url.contains("/locations?query=S%2BU%20M%C3%B6ckernbr%C3%BCcke%20%26%20Co&"))
        #expect(url.contains("addresses=false"))
    }

    @Test func searchUsesBvgFirst() async throws {
        let log = RequestLog()
        let provider = VBBTransportRest { url, _ in
            log.add(url)
            return (Data("[]".utf8), 200)
        }
        _ = try await provider.searchStops("Alex")
        #expect(log.urls.map(\.host) == ["v6.bvg.transport.rest"])
    }

    @Test func fallsBackToNextBase() async throws {
        let log = RequestLog()
        let data = try fixture("vbb-locations")
        let provider = VBBTransportRest { url, _ in
            log.add(url)
            if url.host == "v6.bvg.transport.rest" { throw URLError(.timedOut) }
            return (data, 200)
        }
        let stops = try await provider.searchStops("Alex")
        #expect(!stops.isEmpty)
        #expect(log.urls.map(\.host) == ["v6.bvg.transport.rest", "v6.vbb.transport.rest"])
        let board = try await VBBTransportRest { url, _ in
            url.host == "v6.bvg.transport.rest" ? (Data(), 503) : (try fixture("vbb-departures"), 200)
        }.departures(stop: stop, now: now)
        #expect(board.departures.count == 9)
    }

    @Test func lastErrorIsThrownWhenAllFail() async {
        let provider = VBBTransportRest { url, _ in
            if url.host == "v6.bvg.transport.rest" { throw URLError(.timedOut) }
            return (Data(), 503)
        }
        await #expect(throws: TransitError.unavailable) { try await provider.searchStops("Alex") }
        let reversed = VBBTransportRest { url, _ in
            if url.host == "v6.bvg.transport.rest" { return (Data(), 503) }
            throw URLError(.timedOut)
        }
        await #expect(throws: URLError.self) { try await reversed.searchStops("Alex") }
    }

    @Test func searchIsShorterThanDepartures() async throws {
        let log = RequestLog()
        let provider = VBBTransportRest { url, timeout in
            log.add(url, timeout: timeout)
            return (Data("[]".utf8), 200)
        }
        _ = try await provider.searchStops("Alex")
        #expect(log.timeouts == [VBBTransportRest.searchTimeout])
        #expect(VBBTransportRest.searchTimeout < VBBTransportRest.departuresTimeout)
    }

    @Test(arguments: [
        (429, TransitError.unavailable), (500, .unavailable), (503, .unavailable),
        (404, .invalidResponse),
    ])
    func httpErrorsThrow(status: Int, error: TransitError) async {
        let provider = VBBTransportRest { _, _ in (Data(), status) }
        await #expect(throws: error) { try await provider.departures(stop: stop, now: now) }
        await #expect(throws: error) { try await provider.searchStops("Alex") }
    }

    @Test func networkErrorsArePassedOn() async {
        let provider = VBBTransportRest { _, _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: URLError.self) { try await provider.departures(stop: stop, now: now) }
    }

    // MARK: - Filter und Erreichbarkeit

    private let board = TransitBoard(fetched: now, departures: [
        departure("late", line: "M10", direction: "Nordbahnhof", in: 900),
        departure("gone", in: -31),
        departure("justNow", in: -30),
        departure("delayed", line: "M4", direction: "Falkenberg", in: 600, delay: 480),
        departure("cancelled", line: "M5", direction: "Zingster Str.", in: 300, cancelled: true),
        departure("soon", line: "M10", direction: "", in: 120),
    ])

    @Test func departedAreDroppedAndTheRestSortedByActualTime() {
        let visible = board.visible(options: TransitOptions(), now: now)
        // Geplant lag „delayed“ vor „cancelled“, tatsächlich dahinter.
        #expect(visible.map(\.tripId) == ["justNow", "soon", "cancelled", "delayed", "late"])
    }

    @Test func cancelledDeparturesCountByPlannedTime() {
        var cancelled = departure("x", in: -120, cancelled: true)
        cancelled.expected = now + 600
        let board = TransitBoard(fetched: now, departures: [cancelled])
        #expect(board.visible(options: TransitOptions(), now: now).isEmpty)
    }

    @Test func linesAndDirectionsAreFiltered() {
        func trips(_ lines: [String], _ directions: [String]) -> [String] {
            board.visible(options: TransitOptions(lines: lines, directions: directions), now: now)
                .map(\.tripId)
        }
        #expect(trips(["M10"], []) == ["soon", "late"])
        #expect(trips([], ["Falkenberg"]) == ["delayed"])
        #expect(trips(["M10"], ["Nordbahnhof"]) == ["late"])
        #expect(trips(["M5"], ["Nordbahnhof"]) == [])
    }

    @Test func routesPairLineAndDirection() {
        func trips(_ routes: [TransitRoute]) -> [String] {
            board.visible(options: TransitOptions(routes: routes), now: now).map(\.tripId)
        }
        #expect(trips([TransitRoute(line: "M10", direction: "Nordbahnhof")]) == ["late"])
        #expect(trips([TransitRoute(line: "M5", direction: "Nordbahnhof")]) == [])
        #expect(trips([]).count == board.visible(options: TransitOptions(), now: now).count)
        var options = TransitOptions()
        let route = TransitRoute(line: "M10", direction: "Nordbahnhof")
        options.toggle(route)
        #expect(options.routes == [route])
        options.toggle(route)
        #expect(options.routes.isEmpty)
        #expect(board.availableRoutes.contains(route))
        options.routes = [route, TransitRoute(line: "N42", direction: "Mond")]
        options.prune(available: board)
        #expect(options.routes == [route])
    }

    @Test func availableValuesAreSortedAndUnique() {
        #expect(board.availableLines == ["M4", "M5", "M10"])
        #expect(board.availableDirections == ["Falkenberg", "Hackescher Markt", "Nordbahnhof", "Zingster Str."])
    }

    @Test func minutesAreRoundedDownAndNeverNegative() {
        #expect(departure("a", in: 119).minutesUntil(now: now) == 1)
        #expect(departure("a", in: 120).minutesUntil(now: now) == 2)
        #expect(departure("a", in: 59).minutesUntil(now: now) == 0)
        #expect(departure("a", in: -90).minutesUntil(now: now) == 0)
    }

    @Test func delayShowsOnlyFromOneMinute() {
        #expect(departure("a", in: 60, delay: 59).delayMinutes == nil)
        #expect(departure("a", in: 60, delay: 60).delayMinutes == 1)
        #expect(departure("a", in: 60, delay: -120).delayMinutes == nil)
        #expect(departure("a", in: 60, delay: 300, cancelled: true).delayMinutes == nil)
        #expect(!Signal.transit(departure("a", in: 60, delay: 0)))
        #expect(Signal.transit(departure("a", in: 60, delay: 180)))
        #expect(Signal.transit(departure("a", in: 60, cancelled: true)))
    }

    @Test func reachabilityDependsOnTheWalk() {
        #expect(departure("a", in: 0).isReachable(walkMinutes: 0, now: now))
        #expect(departure("a", in: -20).isReachable(walkMinutes: 0, now: now))
        #expect(departure("a", in: 600).isReachable(walkMinutes: 10, now: now))
        #expect(!departure("a", in: 599).isReachable(walkMinutes: 10, now: now))
        #expect(!departure("a", in: 3600, cancelled: true).isReachable(walkMinutes: 0, now: now))
        #expect(!departure("a", in: 3600, cancelled: true).isReachable(walkMinutes: 10, now: now))
    }

    @Test func pruneRemovesUnknownFilterValues() {
        var options = TransitOptions(lines: ["M10", "N42"], directions: ["Falkenberg", "Mond"])
        options.prune(available: board)
        #expect(options.lines == ["M10"])
        #expect(options.directions == ["Falkenberg"])
    }

    @Test func changingTheStopClearsTheFilters() {
        var options = TransitOptions(stop: stop, lines: ["M4"], directions: ["Falkenberg"])
        options.choose(TransitStop(id: stop.id, name: "Neuer Name"))
        #expect(options.lines == ["M4"])
        #expect(options.stop?.name == "Neuer Name")
        options.choose(TransitStop(id: "1", name: "Anderswo"))
        #expect(options.lines.isEmpty)
        #expect(options.directions.isEmpty)
    }

    @Test func filterTogglesTreatEmptyAsAll() {
        let available = ["M4", "M5", "M10"]
        let without = TransitFilter.toggled("M5", isOn: false, selection: [], available: available)
        #expect(without == ["M4", "M10"])
        #expect(!TransitFilter.isOn("M5", selection: without))
        #expect(TransitFilter.toggled("M5", isOn: true, selection: without, available: available) == [])
        // Die letzte Linie bleibt gewählt.
        #expect(TransitFilter.toggled("M4", isOn: false, selection: ["M4"], available: available) == ["M4"])
        // Was gerade nicht fährt, bleibt zur Wahl.
        #expect(TransitFilter.choices(selection: ["N42"], available: available) == ["M4", "M5", "M10", "N42"])
        #expect(TransitFilter.toggled("M4", isOn: true, selection: ["N42"], available: available) == ["M4", "N42"])
    }

    // MARK: - Zeit

    @Test func refreshAndStaleness() {
        let board = TransitBoard(fetched: now, departures: [])
        #expect(!board.needsRefresh(now: now + 59))
        #expect(board.needsRefresh(now: now + 60))
        #expect(!board.isStale(now: now + 299))
        #expect(board.isStale(now: now + 300))
        // Zurückgestellte Uhr.
        #expect(!board.needsRefresh(now: now - 59))
        #expect(board.needsRefresh(now: now - 3600))
        #expect(!board.isStale(now: now - 3600))
        #expect(!Signal.transit(board, failed: false, now: now))
        #expect(Signal.transit(board, failed: true, now: now))
        #expect(Signal.transit(board, failed: false, now: now + 300))
    }

    @Test func fetchingIsLimited() {
        func should(running: Bool = false, age: TimeInterval?, retry: TimeInterval? = nil) -> Bool {
            TransitSchedule.shouldFetch(
                isRunning: running, board: age.map { TransitBoard(fetched: now - $0, departures: []) },
                retryAfter: retry.map { now + $0 }, now: now
            )
        }
        #expect(should(age: nil))
        #expect(!should(running: true, age: nil))
        #expect(!should(age: 59))
        #expect(should(age: 60))
        #expect(!should(age: 600, retry: 1))
        #expect(should(age: 600, retry: 0))
        #expect(!should(age: nil, retry: 300))
        // Zurückgestellte Uhr.
        #expect(should(age: nil, retry: 3600))
        #expect(TransitSchedule.delay(after: TransitError.unavailable) == 300)
        #expect(TransitSchedule.delay(after: TransitError.invalidResponse) == 60)
        #expect(TransitSchedule.delay(after: URLError(.timedOut)) == 60)
    }

    @Test func onlyRecentBoardsAreCached() {
        let boards = [
            "new": TransitBoard(fetched: now - 86_399, departures: []),
            "old": TransitBoard(fetched: now - 86_400, departures: []),
        ]
        #expect(Array(TransitBoard.cacheable(boards, now: now).keys) == ["new"])
    }

    // MARK: - Codable

    @Test func boardSurvivesTheCache() throws {
        let board = try VBBTransportRest.board(from: fixture("vbb-departures"), fetched: now)
        let cached = try JSONDecoder().decode(TransitBoard.self, from: JSONEncoder().encode(board))
        #expect(cached == board)
    }

    @Test func dockItemRoundTrip() throws {
        let options = TransitOptions(
            style: .small, stop: stop, lines: ["U5"], directions: ["Hönow"], walkMinutes: 7
        )
        let item = DockItem(kind: .widget(.transit(options)))
        let decoded = try JSONDecoder().decode(DockItem.self, from: JSONEncoder().encode(item))
        #expect(decoded == item)
    }

    @Test func decodingIsTolerant() throws {
        func decode(_ json: String) throws -> TransitOptions {
            try JSONDecoder().decode(TransitOptions.self, from: Data(json.utf8))
        }
        #expect(try decode("{}") == TransitOptions())
        #expect(try decode(#"{"style":"riesig","lines":3,"walkMinutes":99}"#).walkMinutes == 30)
        #expect(try decode(#"{"walkMinutes":-5}"#).walkMinutes == 0)
        #expect(try decode(#"{"stop":{"name":"ohne id"}}"#).stop == nil)
        #expect(try decode(#"{"stop":{"id":"","name":"leer"}}"#).stop == nil)
        #expect(try decode(#"{"stop":{"id":"5"}}"#).stop == TransitStop(id: "5", name: ""))
    }

    @Test func widgetNeedsAStop() {
        #expect(DockWidget.transit(TransitOptions()).needsSetup)
        #expect(!DockWidget.transit(TransitOptions(stop: stop)).needsSetup)
        #expect(DockWidget.transit(TransitOptions(style: .small)).widthFactor == 3)
        #expect(DockWidget.transit(TransitOptions(style: .wide)).widthFactor == 3)
    }
}
