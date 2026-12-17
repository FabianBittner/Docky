import AppKit
import DockyCore
import Observation

/// Der Stand aller Player. Gefragt wird nur, solange jemand zusieht.
@MainActor @Observable
final class MusicService {
    private(set) var statuses: [MusicSource: MusicStatus] = [:]
    private(set) var artwork: NSImage?
    /// Hauptfarbe des Covers für die Hintergründe.
    private(set) var tint: NSColor?

    /// Dreht die Schallplatten.
    private(set) var spin = SpinClock()

    var current: NowPlaying? { MusicSelection.current(statuses) }

    /// Der Titel oder die Breite eines Widgets können sich geändert haben.
    @ObservationIgnored var onChange: (() -> Void)?
    /// Ob Mitteilungen der Player gerade etwas bewirken.
    @ObservationIgnored var isActive = false

    @ObservationIgnored private let providers: [MusicProvider]
    @ObservationIgnored private var refreshing: Task<Void, Never>?
    @ObservationIgnored private var artworkID: String?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var commands = 0

    init(providers: [MusicProvider] = MusicSource.allCases.map { ScriptedMusicProvider(source: $0) }) {
        self.providers = providers
        for source in MusicSource.allCases {
            _ = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name(source.changeNotification), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.isActive == true { self?.refresh() }
                }
            }
        }
    }

    func refresh() {
        guard refreshing == nil else { return }
        refreshing = Task { [weak self] in
            await self?.load()
            self?.refreshing = nil
        }
    }

    private func load() async {
        let sent = commands
        var next: [MusicSource: MusicStatus] = [:]
        for provider in providers { next[provider.source] = await provider.status() }
        // Kam währenddessen ein Befehl, ist die Antwort überholt.
        guard sent == commands else { return }
        let before = current
        statuses = next
        updateSpin()
        if current?.trackID != before?.trackID || (current == nil) != (before == nil) { onChange?() }
        loadArtwork()
    }

    /// Läuft neben den Abfragen: Ein zäher Download soll die Anzeige nicht anhalten.
    private func loadArtwork() {
        guard let track = current else {
            artworkTask?.cancel()
            artworkID = nil
            artwork = nil
            tint = nil
            return
        }
        let id = "\(track.source.rawValue):\(track.trackID)"
        guard id != artworkID else { return }
        artworkID = id
        artwork = nil
        tint = nil
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let data = await self?.provider(track.source)?.artwork(for: track)
            guard !Task.isCancelled, let self else { return }
            artwork = data.flatMap(NSImage.init(data:))
            tint = artwork.flatMap(Self.averageColor)
            // Ließ sich ein Cover nicht laden, versucht es die nächste Abfrage wieder.
            if data == nil, track.artworkURL != nil { artworkID = nil }
        }
    }

    func connect(_ source: MusicSource) {
        Task {
            await provider(source)?.requestAccess()
            refresh()
        }
    }

    /// Der Player, den ein Klick öffnet, wenn nichts läuft: Spotify, ersatzweise Apple Music.
    var preferredPlayer: MusicSource? {
        MusicSource.allCases.first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }

    /// Holt den Player nach vorn und startet ihn dafür bei Bedarf.
    func openPlayer() {
        guard let source = preferredPlayer,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID)
        else { return }
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: source.bundleID).isEmpty
        Task {
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            if !wasRunning { try? await Task.sleep(for: .seconds(2)) }
            // Fehlt die Freigabe, gleich danach fragen; abgelehnt bleibt abgelehnt.
            if await provider(source)?.status() == .needsPermission {
                await provider(source)?.requestAccess()
            }
            refresh()
        }
    }

    /// Wirkt auf die Quelle des gezeigten Titels.
    func perform(_ command: MusicCommand) {
        guard let source = current?.source else { return }
        commands += 1
        // Die Anzeige sofort nachziehen, der Player meldet sich erst später.
        if var track = current {
            track.position = track.position(at: Date())
            track.sampled = Date()
            switch command {
            case .playPause: track.isPlaying.toggle()
            case let .seek(seconds): track.position = seconds
            case .next, .previous: break
            }
            statuses[source] = .track(track)
            updateSpin()
        }
        Task {
            await provider(source)?.perform(command)
            try? await Task.sleep(for: .milliseconds(300))
            refresh()
        }
    }

    private func updateSpin() {
        var next = spin
        next.set(playing: current?.isPlaying == true, at: Date())
        if next != spin { spin = next }
    }

    private func provider(_ source: MusicSource) -> MusicProvider? {
        providers.first { $0.source == source }
    }

    private static func averageColor(_ image: NSImage) -> NSColor? {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: 1, height: 1))
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.colorAt(x: 0, y: 0)
    }
}
