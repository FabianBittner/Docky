import AppKit
import DockyCore
import Observation

/// Die echten Schreibtischbilder. macOS ändert dabei nur den gerade sichtbaren Space.
@MainActor struct SystemDesktopImages: DesktopImages {
    var screens: [String] { NSScreen.screens.map(\.identifier) }

    private func screen(_ id: String) -> NSScreen? { NSScreen.screens.first { $0.identifier == id } }

    func current(screen id: String) -> DesktopImage? {
        guard let screen = screen(id), let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return nil }
        let options = NSWorkspace.shared.desktopImageOptions(for: screen)
        return DesktopImage(
            path: url.path(percentEncoded: false),
            scaling: (options?[.imageScaling] as? NSNumber)?.intValue,
            allowsClipping: options?[.allowClipping] as? Bool
        )
    }

    func set(_ image: DesktopImage, screen id: String) throws {
        guard let screen = screen(id) else { return }
        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        if let scaling = image.scaling { options[.imageScaling] = NSNumber(value: scaling) }
        if let clipping = image.allowsClipping { options[.allowClipping] = clipping }
        try NSWorkspace.shared.setDesktopImageURL(URL(filePath: image.path), for: screen, options: options)
    }
}

/// Hält das Hintergrundbild passend zu den Einstellungen.
@MainActor @Observable
final class WallpaperService {
    private(set) var failed = false
    private(set) var canRestore = false

    @ObservationIgnored let directory: URL
    @ObservationIgnored private let manager: WallpaperManager
    @ObservationIgnored private let desktop: any DesktopImages
    @ObservationIgnored private var settings: WallpaperSettings?
    @ObservationIgnored private var shownHour: Int?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init(directory: URL, desktop: any DesktopImages = SystemDesktopImages()) {
        self.directory = directory.appending(path: "Wallpapers")
        self.desktop = desktop
        manager = WallpaperManager(
            desktop: desktop, backupURL: directory.appending(path: "wallpaper-backup.json"),
            ownDirectory: self.directory
        )
        canRestore = manager.hasBackup
    }

    var ringImages: IconStore { IconStore(directory: directory.appending(path: "Ringbilder")) }

    func apply(_ new: WallpaperSettings) {
        guard new != settings else { return }
        settings = new
        pending?.cancel()
        if !new.isActive {
            timer?.invalidate()
            timer = nil
            // Auch nach einem Absturz zurück zum Original.
            if manager.hasBackup { restore() }
            // Ein abgesteckter Bildschirm bekommt sein Original, sobald er wieder da ist.
            if canRestore { watchScreens() } else { stopWatchingScreens() }
            return
        }
        startTimer()
        watchScreens()
        schedule(delay: .milliseconds(400))
    }

    private func restore() {
        do {
            try manager.restore()
            failed = false
        } catch {
            failed = true
        }
        canRestore = manager.hasBackup
        shownHour = nil
    }

    private func schedule(delay: Duration) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.render()
        }
    }

    private func render() async {
        guard let settings, settings.isActive else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        let brightness = settings.effectiveBrightness(hour: hour)
        let ringURL = settings.kind == .ring ? settings.ringImage.flatMap { ringImages.url(for: $0) } : nil
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var ok = true
        var written: Set<String> = []
        for screen in NSScreen.screens {
            let size = CGSize(
                width: screen.frame.width * screen.backingScaleFactor,
                height: screen.frame.height * screen.backingScaleFactor
            )
            // Ein neuer Name, sonst zeigt macOS das alte Bild aus seinem Zwischenspeicher.
            let url = directory.appending(path: "wallpaper-\(UUID().uuidString).jpg")
            let done = await Task.detached(priority: .utility) {
                let ring = ringURL.flatMap { WallpaperRenderer.load($0) }
                guard let image = WallpaperRenderer.image(settings, size: size, brightness: brightness, ring: ring)
                else { return false }
                return WallpaperRenderer.writeJPEG(image, to: url)
            }.value
            guard !Task.isCancelled, self.settings == settings else { return }
            do {
                guard done else { throw CocoaError(.fileWriteUnknown) }
                try manager.apply(DesktopImage(path: url.path(percentEncoded: false), scaling: Int(NSImageScaling.scaleProportionallyUpOrDown.rawValue), allowsClipping: true), screen: screen.identifier)
                written.insert(url.lastPathComponent)
            } catch {
                ok = false
            }
        }
        failed = !ok
        canRestore = manager.hasBackup
        shownHour = hour
        if ok { removeOldImages(except: written) }
    }

    /// Nur selbst erzeugte Bilder.
    private func removeOldImages(except keep: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("wallpaper-")
            && file.pathExtension == "jpg" && !keep.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings?.autoBrightness == true,
                      self.shownHour != Calendar.current.component(.hour, from: Date())
                else { return }
                self.schedule(delay: .zero)
            }
        }
        timer.tolerance = 20
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func watchScreens() {
        guard observers.isEmpty else { return }
        observers = [
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensChanged() }
            },
        ]
    }

    private func screensChanged() {
        if settings?.isActive == true {
            schedule(delay: .seconds(1))
            return
        }
        if manager.hasBackup { restore() }
        if !canRestore { stopWatchingScreens() }
    }

    private func stopWatchingScreens() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}
