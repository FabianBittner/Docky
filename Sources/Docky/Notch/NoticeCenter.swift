import AppKit
import DockyCore
import IOBluetooth
import IOKit
import IOKit.ps
import Network
import Observation

/// Beobachtet das System, solange es Hinweise gibt, und reicht sie nacheinander an die Notch.
/// Alles über öffentliche Schnittstellen.
@MainActor @Observable
final class NoticeCenter {
    private(set) var queue = NoticeQueue()

    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var kinds: Set<NoticeKind> = []
    @ObservationIgnored private var battery: BatteryState?
    @ObservationIgnored private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var powerObserver: (any NSObjectProtocol)?
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var link: NetworkLink??
    @ObservationIgnored private var bluetooth: BluetoothWatcher?
    @ObservationIgnored private var warnedAccessories: Set<String> = []
    @ObservationIgnored private var warnedEvents: Set<String> = []
    @ObservationIgnored private var knownDownloads: Set<String>?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticks = 0

    init(model: AppModel) {
        self.model = model
    }

    var current: Notice? { queue.current }
    private var settings: NoticeSettings { model.document.settings.notch.notices }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func post(_ notice: Notice) {
        guard kinds.contains(notice.kind) else { return }
        queue.add(notice, now: now, duration: settings.duration)
    }

    func dismiss() { queue.dismiss(now: now, duration: settings.duration) }

    /// Beginnt oder beendet die Beobachtung je Art.
    func apply(enabled: Bool) {
        let wanted = enabled ? settings.enabled : []
        guard wanted != kinds else { return }
        kinds = wanted
        watchPower(wanted.contains(.battery))
        watchNetwork(wanted.contains(.network))
        if wanted.contains(.bluetooth) {
            if bluetooth == nil { bluetooth = BluetoothWatcher(post: { [weak self] in self?.post($0) }) }
        } else {
            bluetooth?.stop()
            bluetooth = nil
        }
        if !wanted.contains(.downloads) { knownDownloads = nil }
        if wanted.isEmpty {
            timer?.invalidate()
            timer = nil
            queue = NoticeQueue()
        } else if timer == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            timer.tolerance = 0.3
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func tick() {
        ticks += 1
        var next = queue
        next.advance(now: now, duration: settings.duration)
        if next != queue { queue = next }
        if kinds.contains(.downloads), ticks % 3 == 0 {
            if let listing = try? DownloadsListing.load(SystemActions.downloadsURL, limit: 200) {
                NoticeRules.downloads(listing.files, known: &knownDownloads).forEach(post)
            }
        }
        if kinds.contains(.events), ticks % 15 == 0 {
            let calendar = model.widgets.calendar
            calendar.refresh()
            NoticeRules.events(
                calendar.events, now: Date(), leadMinutes: settings.eventLeadMinutes, warned: &warnedEvents
            ).forEach(post)
        }
        if kinds.contains(.bluetooth), ticks % 60 == 1 {
            NoticeRules.accessories(
                Self.accessoryLevels(), warned: &warnedAccessories, threshold: settings.accessoryBattery
            ).forEach(post)
        }
    }

    // MARK: - Akku

    private func watchPower(_ wanted: Bool) {
        guard wanted != (powerSource != nil) else { return }
        if !wanted {
            if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
            powerSource = nil
            if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
            powerObserver = nil
            return
        }
        battery = Self.readBattery()
        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<NoticeCenter>.fromOpaque(context).takeUnretainedValue().powerChanged()
            }
        }, context)?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        powerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let enabled = ProcessInfo.processInfo.isLowPowerModeEnabled
                if enabled != self.lowPower { self.post(Notice(.battery, .lowPowerMode(enabled))) }
                self.lowPower = enabled
            }
        }
    }

    private func powerChanged() {
        let new = Self.readBattery()
        if let battery, let new {
            NoticeRules.battery(from: battery, to: new, settings: settings).forEach(post)
        }
        battery = new
    }

    /// `nil` bei Macs ohne Akku.
    static func readBattery() -> BatteryState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            return BatteryState(
                percent: current * 100 / max,
                onPower: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isCharged: description[kIOPSIsChargedKey] as? Bool ?? false
            )
        }
        return nil
    }

    // MARK: - Netz

    private func watchNetwork(_ wanted: Bool) {
        guard wanted != (pathMonitor != nil) else { return }
        pathMonitor?.cancel()
        pathMonitor = nil
        link = nil
        guard wanted else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let new: NetworkLink? = path.status != .satisfied ? nil
                : path.usesInterfaceType(.wiredEthernet) ? .wired
                : path.usesInterfaceType(.wifi) ? .wifi : .other
            DispatchQueue.main.async {
                guard let self else { return }
                // Der erste Stand ist nur die Ausgangslage.
                if let before = self.link, before != new {
                    self.post(Notice(.network, new.map { .online($0) } ?? .offline))
                }
                self.link = .some(new)
            }
        }
        monitor.start(queue: DispatchQueue(label: "local.docky.network"))
        pathMonitor = monitor
    }

    // MARK: - Zubehör

    /// Akkustände, die Eingabegeräte in der IORegistry angeben.
    static func accessoryLevels() -> [String: Int] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator
        ) == KERN_SUCCESS else { return [:] }
        defer { IOObjectRelease(iterator) }
        var result: [String: Int] = [:]
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            if let name = property("Product") as? String, let percent = property("BatteryPercent") as? Int {
                result[name] = percent
            }
        }
        return result
    }
}

/// Meldet Bluetooth-Geräte, die sich verbinden oder trennen.
@MainActor
private final class BluetoothWatcher: NSObject {
    private let post: (Notice) -> Void
    private var connect: IOBluetoothUserNotification?
    private var disconnects: [IOBluetoothUserNotification] = []
    /// Beim Anmelden meldet macOS alle schon verbundenen Geräte.
    private let started = Date()

    init(post: @escaping (Notice) -> Void) {
        self.post = post
        super.init()
        // Ohne Begründung im Info.plist (z. B. `swift run`) würde macOS die App beenden.
        guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else { return }
        connect = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
    }

    /// Vor dem Verwerfen aufrufen; die Anmeldungen halten den Beobachter sonst fest.
    func stop() {
        connect?.unregister()
        connect = nil
        disconnects.forEach { $0.unregister() }
        disconnects = []
    }

    // IOBluetooth ruft beide auf einer eigenen Warteschlange auf. Sie dürfen deshalb nicht an
    // den Haupt-Actor gebunden sein, sonst beendet Swift die App.
    @objc private nonisolated func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let event = Event(notification: notification, device: device)
        DispatchQueue.main.async { [weak self] in self?.handleConnected(event) }
    }

    @objc private nonisolated func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let event = Event(notification: notification, device: device)
        DispatchQueue.main.async { [weak self] in self?.handleDisconnected(event) }
    }

    /// Reicht die Objekte auf den Haupt-Thread; dort allein werden sie weiter benutzt.
    private struct Event: @unchecked Sendable {
        let notification: IOBluetoothUserNotification
        let device: IOBluetoothDevice
    }

    private func handleConnected(_ event: Event) {
        // Inzwischen kann die Beobachtung beendet worden sein.
        guard connect != nil else { return }
        if let disconnect = event.device.register(
            forDisconnectNotification: self, selector: #selector(disconnected(_:device:))
        ) {
            disconnects.append(disconnect)
        }
        guard Date().timeIntervalSince(started) > 3 else { return }
        post(Notice(.bluetooth, .deviceConnected(event.device.name ?? "Bluetooth")))
    }

    private func handleDisconnected(_ event: Event) {
        guard connect != nil else { return }
        event.notification.unregister()
        disconnects.removeAll { $0 === event.notification }
        post(Notice(.bluetooth, .deviceDisconnected(event.device.name ?? "Bluetooth")))
    }
}
