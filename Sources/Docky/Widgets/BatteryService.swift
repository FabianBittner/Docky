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

    func tick(_ widgets: [DockWidget]) {
        let options = widgets.compactMap {
            if case let .battery(options) = $0 { options } else { nil }
        }
        // Ein Aufruf ohne Akku-Widget lässt die Werte stehen.
        guard !options.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // Vor der Drossel, damit auch der Wunsch eines Aufrufers zählt, der gerade nicht misst.
        bluetoothDemand.note(options, now: now)
        if let lastRead, now - lastRead < Self.interval { return }
        refreshAccess()
        // Ohne erteilte Freigabe bleibt IOBluetooth unberührt, damit nie eine Abfrage erscheint.
        let usesBluetooth = bluetoothDemand.isCurrent(now: now, interval: Self.interval) && access == .granted
        measure(bluetooth: usesBluetooth ? BatteryReader.bluetoothDevices() : [])
    }

    /// Das Widget ist verschwunden; beim nächsten Mal wird sofort gemessen.
    func pause() {
        lastRead = nil
    }

    /// Der Knopf im Editor: Hier darf macOS nach dem Zugriff fragen.
    func requestBluetooth() {
        let found = BatteryReader.bluetoothDevices()
        refreshAccess()
        measure(bluetooth: found)
    }

    func refreshAccess() {
        let new = BatteryReader.bluetoothAccess
        if new != access { access = new }
    }

    private func measure(bluetooth: [BatteryDevice]) {
        lastRead = ProcessInfo.processInfo.systemUptime
        let new = BatteryDevices.sorted(BatteryDevices.merged(BatteryReader.devices() + bluetooth))
        if new != devices { devices = new }
        var next = history
        next.record(new, at: Date())
        if next != history { history = next }
    }
}
