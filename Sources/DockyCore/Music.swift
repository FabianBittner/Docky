import Foundation

/// Die unterstützten Player, in dieser Reihenfolge bevorzugt.
public enum MusicSource: String, Codable, CaseIterable, Sendable {
    case spotify, appleMusic

    public var bundleID: String {
        switch self {
        case .spotify: "com.spotify.client"
        case .appleMusic: "com.apple.Music"
        }
    }

    public var appName: String {
        switch self {
        case .spotify: "Spotify"
        case .appleMusic: "Apple Music"
        }
    }

    /// Verteilte Mitteilung, die der Player bei jedem Wechsel schickt.
    public var changeNotification: String {
        switch self {
        case .spotify: "com.spotify.client.PlaybackStateChanged"
        case .appleMusic: "com.apple.Music.playerInfo"
        }
    }
}

/// Ein laufender oder angehaltener Titel.
public struct NowPlaying: Equatable, Sendable {
    public var source: MusicSource
    /// Kennung des Titels beim Player, um Cover nur bei Wechseln zu laden.
    public var trackID: String
    public var title: String
    public var artist: String
    public var album: String
    /// Sekunden, 0 wenn unbekannt (etwa bei Radio).
    public var duration: TimeInterval
    /// Stand zum Zeitpunkt `sampled`.
    public var position: TimeInterval
    public var isPlaying: Bool
    public var artworkURL: URL?
    public var sampled: Date

    public init(
        source: MusicSource, trackID: String, title: String, artist: String, album: String = "",
        duration: TimeInterval, position: TimeInterval, isPlaying: Bool,
        artworkURL: URL? = nil, sampled: Date = Date()
    ) {
        self.source = source
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.position = position
        self.isPlaying = isPlaying
        self.artworkURL = artworkURL
        self.sampled = sampled
    }

    /// Position zu einem Zeitpunkt, ohne den Player erneut zu fragen.
    public func position(at date: Date) -> TimeInterval {
        let elapsed = isPlaying ? max(date.timeIntervalSince(sampled), 0) : 0
        let value = position + elapsed
        return duration > 0 ? min(value, duration) : value
    }

    public func progress(at date: Date) -> Double {
        duration > 0 ? position(at: date) / duration : 0
    }
}

/// Was von einem Player gerade zu wissen ist.
public enum MusicStatus: Equatable, Sendable {
    case notRunning
    /// macOS hat noch nicht gefragt, ob Docky den Player steuern darf.
    case needsPermission
    case denied
    /// Läuft, aber ohne Titel.
    case idle
    case track(NowPlaying)

    public var nowPlaying: NowPlaying? {
        if case let .track(track) = self { track } else { nil }
    }
}

public enum MusicCommand: Equatable, Sendable {
    case playPause, next, previous
    /// Zu dieser Sekunde springen.
    case seek(TimeInterval)
}

/// Wie lange sich die Schallplatte schon gedreht hat. Unabhängig von der gemeldeten Position,
/// die bei jeder Abfrage ein wenig springt.
public struct SpinClock: Equatable, Sendable {
    private var turned: TimeInterval = 0
    private var since: Date?

    public init() {}

    public mutating func set(playing: Bool, at date: Date) {
        guard playing != (since != nil) else { return }
        turned = seconds(at: date)
        since = playing ? date : nil
    }

    public func seconds(at date: Date) -> TimeInterval {
        turned + (since.map { max(date.timeIntervalSince($0), 0) } ?? 0)
    }
}

/// Gemeinsame Schnittstelle aller Quellen.
@MainActor
public protocol MusicProvider {
    var source: MusicSource { get }
    /// Fragt nie nach Berechtigungen.
    func status() async -> MusicStatus
    /// Löst bei Bedarf die Berechtigungsfrage von macOS aus.
    func requestAccess() async
    func perform(_ command: MusicCommand) async
    /// Bilddaten des Covers.
    func artwork(for track: NowPlaying) async -> Data?
}

public enum MusicSelection {
    /// Welcher Titel gezeigt wird: ein spielender vor einem angehaltenen, sonst nach Rangfolge.
    public static func current(_ statuses: [MusicSource: MusicStatus]) -> NowPlaying? {
        let tracks = MusicSource.allCases.compactMap { statuses[$0]?.nowPlaying }
        return tracks.first(where: \.isPlaying) ?? tracks.first
    }
}

/// Die AppleScript-Texte der Player und das Lesen ihrer Antworten.
public enum MusicScript {
    /// Trennt die Felder; in Titeln kommt das Zeichen nicht vor.
    static let separator = "\u{1F}"

    private static func tell(_ source: MusicSource, _ body: String) -> String {
        """
        with timeout of 3 seconds
        tell application id "\(source.bundleID)"
        \(body)
        end tell
        end timeout
        """
    }

    /// Alle Zeiten in Millisekunden, damit keine Dezimaltrennzeichen vorkommen.
    public static func status(_ source: MusicSource) -> String {
        let (duration, artwork, id) = switch source {
        case .spotify: ("(duration of dkTrack)", "(artwork url of dkTrack)", "(id of dkTrack)")
        case .appleMusic: ("((duration of dkTrack) * 1000 as integer)", "\"\"", "(persistent ID of dkTrack)")
        }
        return tell(source, """
        if player state is stopped then return ""
        set dkTrack to current track
        set dkSep to character id 31
        set dkLength to 0
        try
        set dkLength to \(duration)
        end try
        set dkCover to ""
        try
        set dkCover to \(artwork)
        end try
        set dkPosition to 0
        try
        set dkPosition to ((player position) * 1000) as integer
        end try
        set dkState to "0"
        if player state is playing then set dkState to "1"
        return dkState & dkSep & \(id) & dkSep & (name of dkTrack) & dkSep & (artist of dkTrack) & dkSep & (album of dkTrack) & dkSep & dkLength & dkSep & dkPosition & dkSep & dkCover
        """)
    }

    public static func command(_ command: MusicCommand, for source: MusicSource) -> String {
        let body = switch command {
        case .playPause: "playpause"
        case .next: "next track"
        case .previous: "previous track"
        case let .seek(seconds):
            "set player position to " + String(
                format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(seconds, 0)
            )
        }
        return tell(source, body)
    }

    /// Nur Apple Music liefert das Cover als Daten.
    public static var appleMusicArtwork: String {
        tell(.appleMusic, "return raw data of artwork 1 of current track")
    }

    public static func parse(_ output: String, source: MusicSource, now: Date) -> MusicStatus {
        let fields = output.components(separatedBy: separator)
        guard fields.count == 8, let length = Double(fields[5]), let position = Double(fields[6])
        else { return .idle }
        let url = URL(string: fields[7]).flatMap { $0.scheme == "https" || $0.scheme == "http" ? $0 : nil }
        return .track(NowPlaying(
            source: source, trackID: fields[1], title: fields[2], artist: fields[3],
            album: fields[4], duration: length / 1000, position: position / 1000,
            isPlaying: fields[0] == "1", artworkURL: url, sampled: now
        ))
    }
}
