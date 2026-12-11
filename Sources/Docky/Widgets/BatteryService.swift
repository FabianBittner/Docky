import DockyCore
import Foundation
import Observation

/// Die Akkustände für alle Akku-Widgets. Ohne eigenen Timer: gemessen wird, solange ein Widget zu
/// sehen ist, und auf den Knopf im Editor.
@MainActor @Observable
final class BatteryService {
    static let interval: TimeInterval = 30

    /// `nil` vor der ersten Messung.
    private(set) var devices: [BatteryDevice]?
    /// Nur im Speicher.
    private(set) var history = BatteryHistory()
    private(set) var access = BluetoothAccess.undetermined

    /// Zeit seit dem Start, damit eine verstellte Uhr nichts aufhält.
    @ObservationIgnored private var lastRead: TimeInterval?
    @ObservationIgnored private var bluetoothDemand = BatteryBluetoothDemand()
    /// Die letzte Messung hat Bluetooth mitgelesen.
    @ObservationIgnored private var readBluetooth = false
    @ObservationIgnored private var isProfiling = false
    /// Die Geräte haben sich geändert; Leisten blenden danach Widgets ein oder aus.
    @ObservationIgnored var onChange: (() -> Void)?

    func tick(_ widgets: [DockWidget]) {
        let options = widgets.compactMap {
            if case let .battery(options) = $0 { options } else { nil }
        }
        // Ein Aufruf ohne Akku-Widget lässt die Werte stehen.
        guard !options.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // Vor der Drossel, damit auch der Wunsch eines Aufrufers zählt, der gerade nicht misst.
        bluetoothDemand.note(options, now: now)
        refreshAccess()
        // Ohne erteilte Freigabe bleibt IOBluetooth unberührt, damit nie eine Abfrage erscheint.
        let usesBluetooth = bluetoothDemand.isCurrent(now: now, interval: Self.interval) && access == .granted
        // Kommt Bluetooth neu hinzu, nicht auf den nächsten Takt warten.
        if let lastRead, now - lastRead < Self.interval, !usesBluetooth || readBluetooth { return }
        if usesBluetooth { measureWithBluetooth() } else { measure(bluetooth: []) }
    }

    /// Das Widget ist verschwunden; beim nächsten Mal wird sofort gemessen.
    func pause() {
        lastRead = nil
    }

    /// Der Knopf im Editor: Hier darf macOS nach dem Zugriff fragen.
    func requestBluetooth() {
        let found = BatteryReader.bluetoothDevices()
        refreshAccess()
        if access == .granted { measureWithBluetooth() } else { measure(bluetooth: found) }
    }

    /// `system_profiler` braucht einen Moment und läuft deshalb abseits des Main Actors.
    private func measureWithBluetooth() {
        guard !isProfiling else { return }
        isProfiling = true
        lastRead = ProcessInfo.processInfo.systemUptime
        readBluetooth = true
        Task {
            let profiled = await BatteryReader.profiledDevices()
            isProfiling = false
            measure(bluetooth: BatteryReader.bluetoothDevices() + profiled)
            readBluetooth = true
        }
    }

    func refreshAccess() {
        let new = BatteryReader.bluetoothAccess
        if new != access { access = new }
    }

    private func measure(bluetooth: [BatteryDevice]) {
        lastRead = ProcessInfo.processInfo.systemUptime
        readBluetooth = !bluetooth.isEmpty
        let new = BatteryDevices.sorted(BatteryDevices.merged(BatteryReader.devices() + bluetooth))
        if new != devices {
            devices = new
            onChange?()
        }
        var next = history
        next.record(new, at: Date())
        if next != history { history = next }
    }
}
