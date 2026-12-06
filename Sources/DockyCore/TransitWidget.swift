import CoreGraphics
import Foundation

public enum TransitStyle: String, Codable, CaseIterable, Sendable {
    /// Die nächste Abfahrt.
    case small
    /// Bis zu drei Abfahrten als Anzeigetafel.
    case wide

    public var widthFactor: CGFloat { WidgetWidth.wide }

    /// So viele Abfahrten zeigt das Widget.
    public var rows: Int {
        switch self {
        case .small: 1
        case .wide: 3
        }
    }
}

public struct TransitStop: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    /// Ort, um gleichnamige Haltestellen zu unterscheiden.
    public var place: String

    public init(id: String, name: String, place: String = "") {
        self.id = id
        self.name = name
        self.place = place
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            name: c.tolerant(.name, ""),
            place: c.tolerant(.place, "")
        )
    }

    /// Schlüssel im Zwischenspeicher.
    public var cacheKey: String { id }
}

public enum TransitProduct: String, Codable, CaseIterable, Sendable {
    case suburban, subway, tram, bus, ferry, express, regional, unknown

    /// Unbekannte Verkehrsmittel machen eine Abfahrt nicht unlesbar.
    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = TransitProduct(rawValue: value) ?? .unknown
    }

    /// Name eines SF-Symbols.
    public var symbol: String {
        switch self {
        case .suburban: "lightrail.fill"
        case .subway: "tram.fill.tunnel"
        case .tram: "tram.fill"
        case .bus: "bus.fill"
        case .ferry: "ferry.fill"
        case .express, .regional: "train.side.front.car"
        case .unknown: "questionmark.circle"
        }
    }
}

/// Eine Linie in eine Richtung, etwa „U2 nach Pankow“.
public struct TransitRoute: Codable, Equatable, Hashable, Sendable {
    public var line: String
    public var direction: String

    public init(line: String, direction: String) {
        self.line = line
        self.direction = direction
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(line: c.tolerant(.line, ""), direction: c.tolerant(.direction, ""))
    }

    public init(_ departure: TransitDeparture) {
        self.init(line: departure.line, direction: departure.direction)
    }
}

public struct TransitOptions: Codable, Equatable, Sendable {
    public static let walkRange = 0...30

    public var style: TransitStyle
    /// `nil`, solange noch keine Haltestelle gewählt ist.
    public var stop: TransitStop?
    /// Gezeigte Linien; leer heißt alle.
    public var lines: [String]
    /// Gezeigte Richtungen; leer heißt alle.
    public var directions: [String]
    /// Gezeigte Linien jeweils mit ihrem Ziel; leer heißt alle. Gilt zusätzlich zu `lines` und `directions`.
    public var routes: [TransitRoute]
    /// Fußweg zur Haltestelle.
    public var walkMinutes: Int

    public init(
        style: TransitStyle = .wide, stop: TransitStop? = nil, lines: [String] = [],
        directions: [String] = [], routes: [TransitRoute] = [], walkMinutes: Int = 0
    ) {
        self.style = style
        self.stop = stop?.id.isEmpty == false ? stop : nil
        self.lines = lines
        self.directions = directions
        self.routes = routes
        self.walkMinutes = min(max(walkMinutes, Self.walkRange.lowerBound), Self.walkRange.upperBound)
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TransitOptions()
        self.init(
            style: c.tolerant(.style, d.style),
            stop: c.tolerant(.stop, d.stop),
            lines: c.tolerant(.lines, d.lines),
            directions: c.tolerant(.directions, d.directions),
            routes: c.tolerant(.routes, d.routes),
            walkMinutes: c.tolerant(.walkMinutes, d.walkMinutes)
        )
    }

    /// Eine andere Haltestelle hat andere Linien, deshalb beginnen die Filter von vorn.
    public mutating func choose(_ new: TransitStop) {
        if new.id != stop?.id {
            lines = []
            directions = []
            routes = []
        }
        stop = new
    }

    /// Entfernt Filterwerte, die in `board` nicht vorkommen. Ein Abruf deckt nur die nächsten
    /// Minuten ab (Nachtlinien fehlen tagsüber), deshalb nie bei jedem Abruf aufrufen.
    public mutating func prune(available board: TransitBoard) {
        let knownLines = Set(board.availableLines)
        let knownDirections = Set(board.availableDirections)
        lines.removeAll { !knownLines.contains($0) }
        directions.removeAll { !knownDirections.contains($0) }
        let knownRoutes = Set(board.availableRoutes)
        routes.removeAll { !knownRoutes.contains($0) }
    }

    /// Ob die Abfahrt zu den gewählten Linien und Zielen passt.
    public func matches(_ departure: TransitDeparture) -> Bool {
        TransitFilter.isOn(departure.line, selection: lines)
            && TransitFilter.isOn(departure.direction, selection: directions)
            && (routes.isEmpty || routes.contains(TransitRoute(departure)))
    }

    /// Schaltet eine Linie samt Ziel um. Leer heißt alle: Die erste Wahl wählt nur diese eine,
    /// und wer die letzte abwählt, sieht wieder alles.
    public mutating func toggle(_ route: TransitRoute) {
        if let index = routes.firstIndex(of: route) {
            routes.remove(at: index)
        } else {
            routes.append(route)
        }
    }
}

/// Die Auswahl in einem Filter, in dem eine leere Liste „alle“ bedeutet.
public enum TransitFilter {
    /// Zur Wahl steht, was gerade fährt, und was schon gewählt ist.
    public static func choices(selection: [String], available: [String]) -> [String] {
        TransitBoard.sortedUnique(available + selection)
    }

    public static func isOn(_ value: String, selection: [String]) -> Bool {
        selection.isEmpty || selection.contains(value)
    }

    /// Die neue Auswahl. Der letzte Wert lässt sich nicht abwählen, denn leer hieße wieder alle.
    public static func toggled(
        _ value: String, isOn: Bool, selection: [String], available: [String]
    ) -> [String] {
        let all = choices(selection: selection, available: available)
        var chosen = Set(selection.isEmpty ? all : selection)
        if isOn {
            chosen.insert(value)
        } else {
            chosen.remove(value)
        }
        guard !chosen.isEmpty else { return selection }
        return chosen.isSuperset(of: all) ? [] : TransitBoard.sortedUnique(Array(chosen))
    }
}

public struct TransitDeparture: Codable, Equatable, Identifiable, Sendable {
    public var tripId: String
    public var line: String
    public var product: TransitProduct
    public var direction: String
    public var planned: Date
    /// Laut Echtzeit; `nil` ohne Meldung oder bei Ausfall.
    public var expected: Date?
    public var delaySeconds: Int?
    public var isCancelled: Bool
    public var platform: String?

    public init(
        tripId: String, line: String, product: TransitProduct, direction: String, planned: Date,
        expected: Date? = nil, delaySeconds: Int? = nil, isCancelled: Bool = false, platform: String? = nil
    ) {
        self.tripId = tripId
        self.line = line
        self.product = product
        self.direction = direction
        self.planned = planned
        self.expected = expected
        self.delaySeconds = delaySeconds
        self.isCancelled = isCancelled
        self.platform = platform
    }

    /// Dieselbe Fahrt kann an mehreren Teilen einer Haltestelle halten.
    public var id: String {
        "\(tripId)|\(planned.timeIntervalSince1970)|\(platform ?? "")"
    }

    /// Wann die Fahrt tatsächlich abfährt; ein Ausfall zählt nach seiner Planzeit.
    public var time: Date { isCancelled ? planned : expected ?? planned }

    /// Volle Minuten Verspätung; `nil` bei pünktlichen, verfrühten und ausgefallenen Fahrten.
    public var delayMinutes: Int? {
        guard !isCancelled, let delaySeconds, delaySeconds >= 60 else { return nil }
        return delaySeconds / 60
    }

    /// Abgerundet und nie negativ.
    public func minutesUntil(now: Date) -> Int {
        max(Int((time.timeIntervalSince(now) / 60).rounded(.down)), 0)
    }

    /// Ob die Fahrt zu Fuß noch zu schaffen ist. Ohne Fußweg gilt das für jede, die stattfindet:
    /// Die Zeiten sind nur auf die Minute genau.
    public func isReachable(walkMinutes: Int, now: Date) -> Bool {
        !isCancelled && (walkMinutes <= 0 || time.timeIntervalSince(now) >= Double(walkMinutes) * 60)
    }
}

/// Die Abfahrten einer Haltestelle zum Zeitpunkt des Abrufs.
public struct TransitBoard: Codable, Equatable, Sendable {
    public var fetched: Date
    public var departures: [TransitDeparture]

    public init(fetched: Date, departures: [TransitDeparture]) {
        self.fetched = fetched
        self.departures = departures
    }

    /// So lange gilt ein Abruf als frisch.
    public static let lifetime: TimeInterval = 60
    /// Ab diesem Alter zeigt das Widget, von wann die Daten sind.
    public static let staleAfter: TimeInterval = 5 * 60
    /// Ältere Abrufe werden nicht aufgehoben.
    public static let cacheAge: TimeInterval = 24 * 60 * 60
    /// So lange bleibt eine Abfahrt nach ihrer Zeit noch stehen.
    public static let grace: TimeInterval = 30

    public func needsRefresh(now: Date) -> Bool {
        // Auch bei zurückgestellter Uhr neu laden.
        abs(now.timeIntervalSince(fetched)) >= Self.lifetime
    }

    public func isStale(now: Date) -> Bool { now.timeIntervalSince(fetched) >= Self.staleAfter }

    /// Die Abfahrten, die zu den Filtern passen und noch nicht weg sind, die nächste zuerst.
    public func visible(options: TransitOptions, now: Date) -> [TransitDeparture] {
        departures
            .filter {
                options.matches($0) && $0.time >= now - Self.grace
            }
            .sorted { ($0.time, $0.line) < ($1.time, $1.line) }
    }

    public var availableLines: [String] { Self.sortedUnique(departures.map(\.line)) }

    public var availableDirections: [String] { Self.sortedUnique(departures.map(\.direction)) }

    /// Jede Linie mit jedem Ziel, zu dem gerade etwas fährt.
    public var availableRoutes: [TransitRoute] {
        Self.sorted(Set(departures.map(TransitRoute.init)).filter { !$0.line.isEmpty })
    }

    /// Nach Linie (Zahlen nach ihrem Wert), dann nach Ziel.
    public static func sorted(_ routes: some Sequence<TransitRoute>) -> [TransitRoute] {
        routes.sorted {
            let order = $0.line.localizedStandardCompare($1.line)
            return order == .orderedSame
                ? $0.direction.localizedStandardCompare($1.direction) == .orderedAscending
                : order == .orderedAscending
        }
    }

    /// Was in den Zwischenspeicher gehört.
    public static func cacheable(_ boards: [String: TransitBoard], now: Date) -> [String: TransitBoard] {
        boards.filter { abs(now.timeIntervalSince($0.value.fetched)) < cacheAge }
    }

    /// Ohne Leeres und Doppeltes, Zahlen nach ihrem Wert („M4“ vor „M10“).
    static func sortedUnique(_ values: [String]) -> [String] {
        Set(values).filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// Wann wieder gefragt werden darf.
public enum TransitSchedule {
    /// Pause nach einem Fehlschlag, etwa ohne Netz.
    public static let retryDelay: TimeInterval = 60
    /// Pause, wenn der Dienst überlastet oder gestört ist.
    public static let unavailableDelay: TimeInterval = 5 * 60

    public static func delay(after error: any Error) -> TimeInterval {
        error as? TransitError == .unavailable ? unavailableDelay : retryDelay
    }

    public static func shouldFetch(
        isRunning: Bool, board: TransitBoard?, retryAfter: Date?, now: Date
    ) -> Bool {
        guard !isRunning, board?.needsRefresh(now: now) != false else { return false }
        guard let retryAfter else { return true }
        // Nach dem Zurückstellen der Uhr läge der Termin sonst beliebig weit in der Zukunft.
        return now >= retryAfter || retryAfter.timeIntervalSince(now) > unavailableDelay
    }
}

extension Signal {
    /// Die Fahrt ist verspätet oder fällt aus.
    public static func transit(_ departure: TransitDeparture) -> Bool {
        departure.isCancelled || departure.delayMinutes != nil
    }

    /// Die Abfahrten sind veraltet oder ließen sich zuletzt nicht erneuern.
    public static func transit(_ board: TransitBoard, failed: Bool, now: Date) -> Bool {
        failed || board.isStale(now: now)
    }
}
