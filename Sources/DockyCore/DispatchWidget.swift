import CoreGraphics
import Foundation

// Das Dispatch-Widget: der Stand der Issues mit dem Label `ai-mgr` in wählbaren Repos.

public enum DispatchStyle: String, Codable, CaseIterable, Sendable {
    /// Der dringendste Eintrag.
    case small
    /// Bis zu drei Einträge als Liste.
    case wide

    public var widthFactor: CGFloat {
        switch self {
        case .small: 2
        case .wide: 4
        }
    }
}

/// Ein Repository auf github.com als `owner/name`.
public struct DispatchRepo: Hashable, Sendable {
    public let owner: String
    public let name: String

    /// `nil` für alles, was kein gültiger Name ist.
    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let owner = String(parts[0])
        let name = String(parts[1])
        guard owner.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_\-]{0,38}/) != nil,
              name.wholeMatch(of: /[A-Za-z0-9._\-]{1,100}/) != nil,
              name != ".", name != ".."
        else { return nil }
        self.owner = owner
        self.name = name
    }

    public var fullName: String { "\(owner)/\(name)" }

    /// GitHub unterscheidet bei Namen keine Groß- und Kleinschreibung.
    public var key: String { fullName.lowercased() }

    public static func == (a: DispatchRepo, b: DispatchRepo) -> Bool { a.key == b.key }

    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
}

public struct DispatchOptions: Codable, Equatable, Sendable {
    /// Mehr Repos kosteten zu viele Anfragen.
    public static let maxRepos = 10

    public var style: DispatchStyle
    /// Ohne Doppelte, höchstens `maxRepos`; leer, solange noch nichts gewählt ist.
    public private(set) var repos: [DispatchRepo]

    public init(style: DispatchStyle = .wide, repos: [DispatchRepo] = []) {
        self.style = style
        self.repos = []
        for repo in repos { add(repo) }
    }

    private enum CodingKeys: String, CodingKey {
        case style, repos
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Ein unlesbarer Name kostet nicht die übrigen.
        let names = c.tolerant(.repos, [Lossy<String>]()).compactMap(\.value)
        self.init(style: c.tolerant(.style, .wide), repos: names.compactMap(DispatchRepo.init))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(style, forKey: .style)
        try c.encode(repos.map(\.fullName), forKey: .repos)
    }

    /// `false`, wenn das Repo schon gewählt oder die Liste voll ist.
    @discardableResult
    public mutating func add(_ repo: DispatchRepo) -> Bool {
        guard !repos.contains(repo), repos.count < Self.maxRepos else { return false }
        repos.append(repo)
        return true
    }

    public mutating func remove(_ repo: DispatchRepo) {
        repos.removeAll { $0 == repo }
    }
}

/// Der Stand eines Issues; die Reihenfolge ist die Dringlichkeit.
public enum DispatchState: String, Codable, CaseIterable, Sendable {
    case ciFailed, review, running, todo

    public var rank: Int { Self.allCases.firstIndex(of: self)! }
}

/// Ergebnis der CI eines Commits. Nur `failed` zählt als rot.
public enum DispatchCI: String, Codable, Sendable {
    case failed, pending, passing, none

    /// Fasst Actions und Commit-Status zusammen.
    public static func combined(_ a: DispatchCI, _ b: DispatchCI) -> DispatchCI {
        for value in [DispatchCI.failed, .pending, .passing] where a == value || b == value {
            return value
        }
        return .none
    }
}

public struct DispatchIssue: Codable, Equatable, Sendable {
    public var number: Int
    public var title: String
    public var url: String
    /// Wie von GitHub geliefert; ändert er sich, werden die Kommentare neu gelesen.
    public var updatedAt: String

    public init(number: Int, title: String, url: String, updatedAt: String = "") {
        self.number = number
        self.title = title
        self.url = url
        self.updatedAt = updatedAt
    }
}

/// Ein offener Pull Request.
public struct DispatchPull: Codable, Equatable, Sendable {
    public var number: Int
    public var url: String
    public var isDraft: Bool
    public var body: String
    public var branch: String
    /// `owner/name` des Repos, aus dem der Branch stammt; leer, wenn es gelöscht ist.
    public var headRepo: String
    public var sha: String

    public init(
        number: Int, url: String, isDraft: Bool = false, body: String = "", branch: String = "",
        headRepo: String = "", sha: String = ""
    ) {
        self.number = number
        self.url = url
        self.isDraft = isDraft
        self.body = body
        self.branch = branch
        self.headRepo = headRepo
        self.sha = sha
    }
}

/// Welcher Pull Request zu welchem Issue gehört.
public enum DispatchLinks {
    /// Die Issues desselben Repos, die der Text beim Zusammenführen schließt („Closes #5“).
    public static func closingReferences(_ body: String, repo: DispatchRepo) -> Set<Int> {
        // Verweise in Kommentaren und Code zählen auch für GitHub nicht.
        let text = body
            .replacing(/(?s)<!--.*?-->/, with: " ")
            .replacing(/(?s)```.*?```/, with: " ")
            .replacing(/`[^`\n]*`/, with: " ")
        let pattern = /(?i)\b(?:close[sd]?|fix(?:es|ed)?|resolve[sd]?)\b:?[ \t]+(?:https:\/\/github\.com\/([A-Za-z0-9_.\-]+\/[A-Za-z0-9_.\-]+)\/issues\/|([A-Za-z0-9_.\-]+\/[A-Za-z0-9_.\-]+)?#)([0-9]+)\b/
        var numbers: Set<Int> = []
        for match in text.matches(of: pattern) {
            if let other = match.1 ?? match.2, other.lowercased() != repo.key { continue }
            if let number = Int(match.3) { numbers.insert(number) }
        }
        return numbers
    }

    /// Die Nummer aus einem Dispatch-Branch `mam/<n>-…`.
    public static func branchIssue(_ branch: String) -> Int? {
        branch.prefixMatch(of: /mam\/([0-9]+)-/).flatMap { Int($0.1) }
    }

    public static func issues(of pull: DispatchPull, repo: DispatchRepo) -> Set<Int> {
        var numbers = closingReferences(pull.body, repo: repo)
        // Den Branchnamen eines Forks wählt ein Fremder.
        if pull.headRepo.lowercased() == repo.key, let number = branchIssue(pull.branch) {
            numbers.insert(number)
        }
        return numbers
    }

    /// Je Issue-Nummer die zugehörigen Pull Requests.
    public static func assign(
        _ pulls: [DispatchPull], to issues: [DispatchIssue], repo: DispatchRepo
    ) -> [Int: [DispatchPull]] {
        let known = Set(issues.map(\.number))
        var result: [Int: [DispatchPull]] = [:]
        for pull in pulls {
            for number in Self.issues(of: pull, repo: repo) where known.contains(number) {
                result[number, default: []].append(pull)
            }
        }
        return result
    }

    /// Der Kommentar, mit dem Dispatch ein Issue belegt.
    public static func isClaim(_ comment: String) -> Bool {
        comment.contains("<!-- my-ai-manager:claim=")
    }
}

/// Ein Pull Request mit dem Ergebnis seiner CI.
public struct DispatchCheckedPull: Equatable, Sendable {
    public var pull: DispatchPull
    public var ci: DispatchCI

    public init(pull: DispatchPull, ci: DispatchCI) {
        self.pull = pull
        self.ci = ci
    }

    /// Was dieser Pull Request allein über sein Issue sagt.
    public var state: DispatchState {
        if ci == .failed { return .ciFailed }
        return pull.isDraft ? .running : .review
    }
}

extension DispatchState {
    /// Der Stand eines Issues: erst CI rot, dann Review, dann läuft, sonst Todo. Bei mehreren
    /// Pull Requests entscheidet der dringendste, unter gleichen der neueste; er wird geöffnet.
    public static func resolve(
        pulls: [DispatchCheckedPull], isClaimed: Bool
    ) -> (state: DispatchState, pull: DispatchPull?) {
        let leading = pulls.min {
            ($0.state.rank, -$0.pull.number) < ($1.state.rank, -$1.pull.number)
        }
        if let leading { return (leading.state, leading.pull) }
        return (isClaimed ? .running : .todo, nil)
    }
}

/// Eine Zeile des Widgets.
public struct DispatchEntry: Codable, Equatable, Identifiable, Sendable {
    public var repo: String
    public var number: Int
    public var title: String
    public var state: DispatchState
    public var issueURL: String
    public var pullNumber: Int?
    public var pullURL: String?
    public var updatedAt: String

    public init(
        repo: String, number: Int, title: String, state: DispatchState, issueURL: String,
        pullNumber: Int? = nil, pullURL: String? = nil, updatedAt: String = ""
    ) {
        self.repo = repo
        self.number = number
        self.title = title
        self.state = state
        self.issueURL = issueURL
        self.pullNumber = pullNumber
        self.pullURL = pullURL
        self.updatedAt = updatedAt
    }

    public var id: String { "\(repo)#\(number)" }

    /// Was der Klick öffnet: den Pull Request, sonst das Issue; nie eine fremde Adresse.
    public var link: URL? {
        pullURL.flatMap(GitHubLink.url) ?? GitHubLink.url(issueURL)
    }

    /// Dringendes zuerst, darunter zuletzt Geändertes.
    public static func sorted(_ entries: [DispatchEntry]) -> [DispatchEntry] {
        entries.sorted {
            if $0.state != $1.state { return $0.state.rank < $1.state.rank }
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return ($0.repo, -$0.number) < ($1.repo, -$1.number)
        }
    }
}

/// Adressen, die im Browser geöffnet werden dürfen.
public enum GitHubLink {
    /// Nur `https` mit genau dem Host `github.com`, ohne Anmeldedaten und Port.
    public static func url(_ text: String) -> URL? {
        guard let components = URLComponents(string: text),
              components.scheme == "https", components.host == "github.com",
              components.user == nil, components.password == nil, components.port == nil
        else { return nil }
        return components.url
    }
}

/// Warum nichts oder nur Altes zu sehen ist.
public enum DispatchNotice: Equatable, Sendable {
    case chooseRepos
    /// Der Schlüsselbund wurde noch nicht gelesen, oder der erste Abruf läuft.
    case loading
    case missingToken
    /// Der Schlüsselbund gibt den Token nur nach Zustimmung heraus.
    case keychainLocked
    /// GitHub lehnt den Token ab.
    case invalidToken
    case problem(DispatchProblem)
    /// Alles geladen, nichts offen.
    case empty
}

/// Was das Widget zeigt.
public enum DispatchDisplay: Equatable, Sendable {
    case notice(DispatchNotice)
    /// `isOutdated`: ein Repo ließ sich zuletzt nicht oder lange nicht erneuern.
    case board([DispatchEntry], isOutdated: Bool, problem: DispatchProblem?)

    /// Ab diesem Alter gelten Daten als veraltet.
    public static let staleAfter: TimeInterval = 10 * 60

    public static func make(
        options: DispatchOptions, token: TokenState, cache: DispatchCache, now: Date
    ) -> DispatchDisplay {
        guard !options.repos.isEmpty else { return .notice(.chooseRepos) }
        switch token {
        case .unread: return .notice(.loading)
        case .missing: return .notice(.missingToken)
        case .locked: return .notice(.keychainLocked)
        case .available: break
        }
        if cache.block?.problem == .unauthorized { return .notice(.invalidToken) }

        let repos = options.repos.map { cache.repos[$0.key] }
        let boards = repos.compactMap { $0?.board }
        let entries = DispatchEntry.sorted(boards.flatMap(\.entries))
        // Eine Sperre betrifft nur, solange sie läuft.
        let blocked = cache.block.flatMap { $0.until > now ? $0.problem : nil }
        let problem = blocked ?? repos.compactMap { $0?.problem }.first
        if entries.isEmpty {
            if let problem { return .notice(.problem(problem)) }
            return .notice(boards.count < repos.count ? .loading : .empty)
        }
        let isOld = boards.contains { now.timeIntervalSince($0.fetched) >= staleAfter }
        return .board(entries, isOutdated: problem != nil || isOld, problem: problem)
    }
}

/// Was ein Klick auf das Widget auslöst, immer genau eines.
public enum DispatchClick: Equatable, Sendable {
    case editWidget
    case openSettings
    case open(URL)
    case nothing

    /// - Parameter point: In Punkten, von der oberen linken Ecke der Kachel.
    public static func action(
        _ display: DispatchDisplay, style: DispatchStyle, at point: CGPoint?, size: CGFloat
    ) -> DispatchClick {
        switch display {
        case .notice(.chooseRepos): return .editWidget
        case .notice(.missingToken), .notice(.keychainLocked), .notice(.invalidToken),
             .notice(.problem(.unauthorized)):
            return .openSettings
        case .notice: return .nothing
        case let .board(entries, _, _):
            guard let point,
                  let index = DispatchWidgetGeometry.index(
                      at: point, style: style, count: entries.count, size: size
                  ),
                  let url = entries[index].link
            else { return .nothing }
            return .open(url)
        }
    }
}

/// Wo die Einträge liegen; die Ansicht zeichnet an denselben Stellen.
public enum DispatchWidgetGeometry {
    /// So viele Einträge zeigt das Widget höchstens.
    public static func capacity(_ style: DispatchStyle) -> Int {
        switch style {
        case .small: 1
        case .wide: 3
        }
    }

    /// So viele Einträge passen nicht mehr hinein.
    public static func overflow(count: Int, style: DispatchStyle) -> Int {
        max(count - capacity(style), 0)
    }

    /// Höhe einer Zeile und Ränder der breiten Form, in Vielfachen der Kachelhöhe.
    private static let row: CGFloat = 0.28
    private static let inset: CGFloat = 0.12
    /// Die Spalte rechts für Restzähler und Warnzeichen.
    public static let sideWidth: CGFloat = 0.5

    /// Die Rahmen der gezeigten Einträge, in Punkten.
    public static func frames(style: DispatchStyle, count: Int, size: CGFloat) -> [CGRect] {
        let shown = min(max(count, 0), capacity(style))
        switch style {
        case .small:
            return shown == 0 ? [] : [CGRect(x: 0, y: 0, width: style.widthFactor * size, height: size)]
        case .wide:
            let top = (1 - CGFloat(shown) * row) / 2
            let width = style.widthFactor - inset - sideWidth
            return (0..<shown).map {
                CGRect(
                    x: inset * size, y: (top + CGFloat($0) * row) * size,
                    width: width * size, height: row * size
                )
            }
        }
    }

    public static func index(at point: CGPoint, style: DispatchStyle, count: Int, size: CGFloat) -> Int? {
        frames(style: style, count: count, size: size).firstIndex { $0.contains(point) }
    }
}

extension Signal {
    /// Nur eine rote CI verlangt Aufmerksamkeit.
    public static func dispatch(_ state: DispatchState) -> Bool { state == .ciFailed }

    /// Die Daten sind veraltet oder unvollständig.
    public static func dispatch(isOutdated: Bool) -> Bool { isOutdated }
}

/// Ein unlesbarer Eintrag kostet nicht die ganze Liste.
struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}
