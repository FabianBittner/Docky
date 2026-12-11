import Foundation
import Testing
@testable import DockyCore

private func device(
    _ id: String, _ percent: Int?, name: String? = nil, kind: BatteryDeviceKind = .mouse,
    onPower: Bool? = nil, bluetoothOnly: Bool = false
) -> BatteryDevice {
    BatteryDevice(
        id: id, name: name ?? id, kind: kind, percent: percent, onPower: onPower,
        isBluetoothOnly: bluetoothOnly
    )
}

private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

@Suite struct BatteryOptionsTests {
    @Test func widths() {
        #expect(DockWidget.battery(BatteryOptions()).widthFactor == 1)
        #expect(DockWidget.battery(BatteryOptions(style: .wide)).widthFactor == 2.6)
        #expect(DockWidget.battery(BatteryOptions()).kind == .battery)
    }

    @Test func roundTrip() throws {
        let options = BatteryOptions(style: .wide, showsBluetooth: true)
        let data = try JSONEncoder().encode(options)
        #expect(try JSONDecoder().decode(BatteryOptions.self, from: data) == options)
    }

    @Test(arguments: ["{}", #"{"style": "rund", "showsBluetooth": "ja"}"#, #"{"style": 3, "showsBluetooth": null}"#])
    func missingOrBrokenFieldsFallBack(json: String) throws {
        let options = try JSONDecoder().decode(BatteryOptions.self, from: Data(json.utf8))
        #expect(options == BatteryOptions())
        #expect(!options.showsBluetooth)
    }

    @Test func brokenOptionsKeepTheWidget() throws {
        let json = #"{"id": "6F1E7C0A-1111-4222-8333-444455556666", "type": "widget", "widget": "battery", "options": 7}"#
        let item = try JSONDecoder().decode(DockItem.self, from: Data(json.utf8))
        #expect(item.kind == .widget(.battery(BatteryOptions())))
    }

    @Test func bluetoothOnlyDevicesNeedTheOption() {
        let devices = [device("a", 50), device("b", nil, bluetoothOnly: true)]
        #expect(BatteryOptions().visible(devices).map(\.id) == ["a"])
        #expect(BatteryOptions(showsBluetooth: true).visible(devices).map(\.id) == ["a", "b"])
    }
}

@Suite struct BatteryBluetoothDemandTests {
    private let with = BatteryOptions(showsBluetooth: true)
    private let without = BatteryOptions()

    @Test func nobodyAsked() {
        var demand = BatteryBluetoothDemand()
        #expect(!demand.isCurrent(now: 0, interval: 30))
        demand.note([without], now: 100)
        #expect(!demand.isCurrent(now: 100, interval: 30))
    }

    @Test func otherCallersKeepTheWish() {
        var demand = BatteryBluetoothDemand()
        demand.note([without, with], now: 100)
        demand.note([without], now: 125)
        #expect(demand.isCurrent(now: 130, interval: 30))
    }

    @Test func wishExpiresAfterIntervalAndLeeway() {
        var demand = BatteryBluetoothDemand()
        demand.note([with], now: 100)
        let last = 130 + BatteryBluetoothDemand.leeway
        #expect(demand.isCurrent(now: last, interval: 30))
        #expect(!demand.isCurrent(now: last + 1, interval: 30))
        demand.note([with], now: last + 1)
        #expect(demand.isCurrent(now: last + 1, interval: 30))
    }
}

@Suite struct BatteryDeviceTests {
    @Test(arguments: [-1, 101, 255, Int.max])
    func invalidLevelsAreUnknown(percent: Int) {
        #expect(device("a", percent).percent == nil)
    }

    @Test(arguments: [0, 1, 100])
    func validLevelsStay(percent: Int) {
        #expect(device("a", percent).percent == percent)
    }

    @Test func identifiersShareOneSpelling() {
        #expect(BatteryDevice.identifier("AA-BB-CC-DD-EE-0F") == "aabbccddee0f")
        #expect(BatteryDevice.identifier("aa:bb:cc:dd:ee:0f") == "aabbccddee0f")
        #expect(BatteryDevice.identifier("AABBCCDDEE0F") == "aabbccddee0f")
        // Andere Seriennummern bleiben, wie sie sind.
        #expect(BatteryDevice.identifier(" AB-12 ") == "AB-12")
    }

    @Test(arguments: [nil, "", "   ", "000000000000", "00-00-00-00-00-00"])
    func placeholdersAreNoIdentifier(raw: String?) {
        #expect(BatteryDevice.identifier(raw) == nil)
    }

    @Test func kinds() {
        #expect(BatteryDeviceKind.guess(name: "Magic Trackpad", usage: 2) == .trackpad)
        #expect(BatteryDeviceKind.guess(name: "Magic Keyboard") == .keyboard)
        #expect(BatteryDeviceKind.guess(name: "Alte Maus") == .mouse)
        #expect(BatteryDeviceKind.guess(name: "AirPods Pro") == .headphones)
        #expect(BatteryDeviceKind.guess(name: "MX", usage: 2) == .mouse)
        #expect(BatteryDeviceKind.guess(name: "K380", usage: 6) == .keyboard)
        #expect(BatteryDeviceKind.guess(name: "WH-1000", major: 0x04, minor: 0x06) == .headphones)
        #expect(BatteryDeviceKind.guess(name: "Box", major: 0x04, minor: 0x05) == .other)
        #expect(BatteryDeviceKind.guess(name: "K", major: 0x05, minor: 0x10) == .keyboard)
        #expect(BatteryDeviceKind.guess(name: "M", major: 0x05, minor: 0x20) == .mouse)
        #expect(BatteryDeviceKind.guess(name: "Gamepad", major: 0x05, minor: 0x02) == .other)
    }

    @Test func phonesComputersAndWatchesAreNoAccessories() {
        for major in [0x01, 0x02, 0x07] { #expect(!BatteryDeviceKind.isAccessory(bluetoothMajor: major)) }
        for major in [0x00, 0x04, 0x05] { #expect(BatteryDeviceKind.isAccessory(bluetoothMajor: major)) }
    }
}

@Suite struct BatteryIdentifierTests {
    private let address = "AA-BB-CC-DD-EE-01"

    @Test func serialFromPowerSourcesFindsTheEntryWithAddress() {
        let identifiers = BatteryIdentifiers([(address, "SERIAL-1")])
        let registry = identifiers.id(address: address, serial: "SERIAL-1")
        #expect(registry == "aabbccddee01")
        #expect(identifiers.id(serial: " SERIAL-1 ") == registry)
        // Die Bluetooth-Liste kennt nur die Adresse, in anderer Schreibweise.
        #expect(identifiers.id(address: "aa:bb:cc:dd:ee:01", serial: nil) == registry)

        let merged = BatteryDevices.merged([
            device(identifiers.id(serial: "SERIAL-1")!, nil),
            device(registry!, 55),
            device(BatteryDevice.identifier("aa:bb:cc:dd:ee:01")!, nil, bluetoothOnly: true),
        ])
        #expect(merged.count == 1)
        #expect(merged.first?.percent == 55)
    }

    @Test func serialFromPowerSourcesMayBeTheAddress() {
        let identifiers = BatteryIdentifiers([(address, "SERIAL-1")])
        #expect(identifiers.id(serial: "aa:bb:cc:dd:ee:01") == "aabbccddee01")
    }

    @Test func entryWithoutAddressJoinsItsSibling() {
        let identifiers = BatteryIdentifiers([(address, "SERIAL-1"), (nil, "SERIAL-1")])
        #expect(identifiers.id(address: nil, serial: "SERIAL-1") == "aabbccddee01")
    }

    @Test func withoutAddressTheSerialCounts() {
        let identifiers = BatteryIdentifiers([(nil, "SERIAL-1")])
        #expect(identifiers.id(address: nil, serial: "SERIAL-1") == "SERIAL-1")
        #expect(identifiers.id(serial: "SERIAL-1") == "SERIAL-1")
        #expect(identifiers.id(serial: "other") == "other")
        #expect(identifiers.id(address: "", serial: "000000000000") == nil)
        #expect(identifiers.id(serial: nil) == nil)
    }

    @Test func sameNameStaysApart() {
        let second = "AA-BB-CC-DD-EE-02"
        let identifiers = BatteryIdentifiers([(address, "SERIAL-1"), (second, "SERIAL-2")])
        let merged = BatteryDevices.merged([
            device(identifiers.id(serial: "SERIAL-2")!, 20, name: "Magic Mouse"),
            device(identifiers.id(address: address, serial: "SERIAL-1")!, 80, name: "Magic Mouse"),
            device(identifiers.id(address: second, serial: "SERIAL-2")!, nil, name: "Magic Mouse"),
        ])
        #expect(merged.map(\.id) == ["aabbccddee02", "aabbccddee01"])
        #expect(merged.map(\.percent) == [20, 80])
    }

    @Test func sharedSerialJoinsNothing() {
        let second = "AA-BB-CC-DD-EE-02"
        let identifiers = BatteryIdentifiers([(address, "SAME"), (second, "SAME")])
        #expect(identifiers.id(serial: "SAME") == "SAME")
        #expect(identifiers.id(address: address, serial: "SAME") == "aabbccddee01")
        #expect(identifiers.id(address: second, serial: "SAME") == "aabbccddee02")
    }
}

@Suite struct BatteryTimeTests {
    @Test func untilEmptyOnBattery() {
        #expect(BatteryTime.reading(isCharging: false, onPower: false, toEmpty: 185, toFull: 0) == .minutes(185))
        #expect(BatteryTime.reading(isCharging: false, onPower: false, toEmpty: -1, toFull: 0) == .calculating)
    }

    @Test func untilFullWhileCharging() {
        #expect(BatteryTime.reading(isCharging: true, onPower: true, toEmpty: 0, toFull: 42) == .minutes(42))
        #expect(BatteryTime.reading(isCharging: true, onPower: true, toEmpty: 0, toFull: -1) == .calculating)
    }

    @Test func unknownWithoutUsableValue() {
        #expect(BatteryTime.reading(isCharging: false, onPower: true, toEmpty: 90, toFull: 0) == .unknown)
        #expect(BatteryTime.reading(isCharging: nil, onPower: nil, toEmpty: 90, toFull: 90) == .unknown)
        #expect(BatteryTime.reading(isCharging: false, onPower: false, toEmpty: nil, toFull: nil) == .unknown)
        #expect(BatteryTime.reading(isCharging: false, onPower: false, toEmpty: 0, toFull: nil) == .unknown)
        #expect(BatteryTime.reading(isCharging: true, onPower: true, toEmpty: nil, toFull: -7) == .unknown)
    }

    @Test func clock() {
        #expect(BatteryTime.clock(5) == "0:05")
        #expect(BatteryTime.clock(185) == "3:05")
        #expect(BatteryTime.clock(600) == "10:00")
        #expect(BatteryTime.clock(-3) == "0:00")
    }
}

@Suite struct BatteryListTests {
    @Test func mergingPrefersKnownValues() {
        let merged = BatteryDevices.merged([
            BatteryDevice(id: "a", name: "", kind: .other),
            BatteryDevice(id: "a", name: "Maus", kind: .mouse, percent: 40, isCharging: true, time: .minutes(30)),
            BatteryDevice(id: "a", name: "Anders", kind: .keyboard, percent: 90, isBluetoothOnly: true),
        ])
        #expect(merged == [
            BatteryDevice(id: "a", name: "Maus", kind: .mouse, percent: 40, isCharging: true, time: .minutes(30)),
        ])
    }

    @Test func knownLevelWinsInEitherOrder() {
        let known = device("a", 33)
        let unknown = device("a", nil, bluetoothOnly: true)
        for entries in [[known, unknown], [unknown, known]] {
            let merged = BatteryDevices.merged(entries)
            #expect(merged.count == 1)
            #expect(merged.first?.percent == 33)
            #expect(merged.first?.isBluetoothOnly == false)
        }
    }

    @Test func invalidLevelDoesNotHideAKnownOne() {
        #expect(BatteryDevices.merged([device("a", 200), device("a", 12)]).first?.percent == 12)
    }

    @Test func sameNameDifferentIdentifierStaysApart() {
        let merged = BatteryDevices.merged([
            device("b", 80, name: "Magic Mouse"), device("a", 20, name: "Magic Mouse"),
        ])
        #expect(merged.map(\.id) == ["b", "a"])
        #expect(BatteryDevices.sorted(merged).map(\.id) == ["a", "b"])
    }

    @Test func sortsLowestFirstAndUnknownLast() {
        let devices = [
            device("u", nil, name: "A"), device("high", 90), device("low", 5), device("none", 300, name: "B"),
            device("empty", 0),
        ]
        #expect(BatteryDevices.sorted(devices).map(\.id) == ["empty", "low", "high", "u", "none"])
    }

    @Test func tiesAreOrderedByNameThenIdentifier() {
        let devices = [
            device("3", 50, name: "B"), device("2", 50, name: "A"), device("1", 50, name: "B"),
            device("5", nil, name: "Z"), device("4", nil, name: "Z"),
        ]
        let expected = ["2", "1", "3", "4", "5"]
        #expect(BatteryDevices.sorted(devices).map(\.id) == expected)
        #expect(BatteryDevices.sorted(devices.reversed()).map(\.id) == expected)
    }

    @Test func cellsFitOrEndInMore() {
        let devices = (1...6).map { (number: Int) in device("\(number)", number) }
        let all = BatteryDevices.cells(Array(devices.prefix(4)), capacity: 4)
        #expect(all.shown.count == 4)
        #expect(all.more == 0)
        let some = BatteryDevices.cells(devices, capacity: 4)
        #expect(some.shown.map(\.id) == ["1", "2", "3"])
        #expect(some.more == 3)
        let none = BatteryDevices.cells(devices, capacity: 0)
        #expect(none.shown.isEmpty)
        #expect(none.more == 6)
        #expect(BatteryDevices.cells([], capacity: 4).shown.isEmpty)
    }
}

@Suite struct BatteryWarningTests {
    private let settings = NoticeSettings(lowBattery: 20, criticalBattery: 10, accessoryBattery: 30)

    private func mac(_ percent: Int?, onPower: Bool?) -> BatteryDevice {
        device(BatteryDevice.macID, percent, kind: .mac, onPower: onPower)
    }

    @Test func macWithoutPower() {
        #expect(BatteryWarning.of(mac(21, onPower: false), settings: settings) == .none)
        #expect(BatteryWarning.of(mac(20, onPower: false), settings: settings) == .low)
        #expect(BatteryWarning.of(mac(10, onPower: false), settings: settings) == .critical)
        #expect(BatteryWarning.of(mac(nil, onPower: false), settings: settings) == .none)
    }

    @Test func macOnPowerNeverWarns() {
        #expect(BatteryWarning.of(mac(1, onPower: true), settings: settings) == .none)
        #expect(BatteryWarning.of(mac(1, onPower: nil), settings: settings) == .none)
    }

    @Test func criticalAboveLow() {
        let turned = NoticeSettings(lowBattery: 10, criticalBattery: 25)
        #expect(BatteryWarning.of(mac(25, onPower: false), settings: turned) == .critical)
        #expect(BatteryWarning.of(mac(26, onPower: false), settings: turned) == .none)
    }

    @Test func accessoriesUseOnlyTheirThreshold() {
        #expect(BatteryWarning.of(device("a", 30), settings: settings) == .low)
        #expect(BatteryWarning.of(device("a", 1), settings: settings) == .low)
        #expect(BatteryWarning.of(device("a", 31, onPower: false), settings: settings) == .none)
        #expect(BatteryWarning.of(device("a", nil), settings: settings) == .none)
    }

    @Test func mostCriticalPrefersWarnings() {
        // Der Mac am Netz warnt nicht, auch wenn sein Stand niedriger ist.
        let devices = [mac(15, onPower: true), device("a", 25), device("b", 80)]
        #expect(BatteryDevices.mostCritical(devices, settings: settings)?.id == "a")
        let critical = [mac(10, onPower: false), device("a", 5)]
        #expect(BatteryDevices.mostCritical(critical, settings: settings)?.id == BatteryDevice.macID)
        #expect(BatteryDevices.mostCritical([device("u", nil), device("b", 80)], settings: settings)?.id == "b")
        #expect(BatteryDevices.mostCritical([device("u", nil)], settings: settings)?.id == "u")
        #expect(BatteryDevices.mostCritical([], settings: settings) == nil)
    }

    @Test func signalOnlyForWarnings() {
        #expect(!Signal.battery(.none))
        #expect(Signal.battery(.low))
        #expect(Signal.battery(.critical))
    }
}

@Suite struct BatteryHistoryTests {
    @Test func recordsPerDeviceWithTimes() {
        var history = BatteryHistory()
        history.record([device("a", 80), device("b", 20)], at: start)
        history.record([device("a", 79)], at: start + 60)
        #expect(history.samples(for: "a").map(\.percent) == [80, 79])
        #expect(history.samples(for: "a").map(\.date) == [start, start + 60])
        #expect(history.samples(for: "b").map(\.percent) == [20])
    }

    @Test func denseMeasurementsReplaceTheLastValue() {
        var history = BatteryHistory()
        history.record([device("a", 80)], at: start)
        history.record([device("a", 78)], at: start + 5)
        #expect(history.samples(for: "a") == [.init(date: start, percent: 78)])
        history.record([device("a", 77)], at: start + 31)
        #expect(history.samples(for: "a").count == 2)
    }

    @Test func unknownLevelsLeaveAGap() {
        var history = BatteryHistory()
        history.record([device("a", nil)], at: start)
        #expect(history.samples(for: "a").isEmpty)
    }

    @Test func seriesKeepsGaps() {
        var history = BatteryHistory()
        history.record([device("a", 90)], at: start)
        history.record([device("a", 70)], at: start + 31 * 60)
        history.record([device("a", 50)], at: start + 32 * 60)
        let series = history.series(for: "a", now: start + 32 * 60, count: 6)
        #expect(series == [nil, nil, 0.9, nil, nil, 0.6])
        #expect(history.series(for: "x", now: start, count: 3) == [nil, nil, nil])
        #expect(history.series(for: "a", now: start, count: 0).isEmpty)
    }

    @Test func oldSamplesAndVanishedDevicesExpire() {
        var history = BatteryHistory()
        history.record([device("a", 80), device("gone", 40)], at: start)
        history.record([device("a", 70)], at: start + 30 * 60)
        #expect(history.samples(for: "gone").count == 1)
        history.record([device("a", 60)], at: start + BatteryHistory.window + 1)
        #expect(history.samples(for: "gone").isEmpty)
        #expect(history.samples(for: "a").map(\.percent) == [70, 60])
        history.record([], at: start + 3 * BatteryHistory.window)
        #expect(history == BatteryHistory())
    }

    @Test func staysBelowTheLimit() {
        var history = BatteryHistory()
        for index in 0..<300 {
            history.record([device("a", 50)], at: start + Double(index) * BatteryHistory.spacing)
        }
        #expect(history.samples(for: "a").count <= BatteryHistory.limit)
    }

    @Test func clockSetBackDropsTheFuture() {
        var history = BatteryHistory()
        history.record([device("a", 80)], at: start + 600)
        history.record([device("a", 70)], at: start)
        #expect(history.samples(for: "a") == [.init(date: start, percent: 70)])
    }
}

@Suite struct BatterySelectionTests {
    private let mac = BatteryDevice(id: BatteryDevice.macID, name: "Mac", kind: .mac, percent: 80)
    private let mouse = BatteryDevice(id: "aabbccddee01", name: "Mouse", kind: .mouse, percent: 40)

    @Test func selectionFiltersAndHidesWhenDisconnected() {
        let options = BatteryOptions(selection: [BatteryChoice(mouse)])
        #expect(options.visible([mac, mouse]) == [mouse])
        #expect(!options.hidesInDock(nil))
        #expect(!options.hidesInDock([mac, mouse]))
        #expect(options.hidesInDock([mac]))
        #expect(!BatteryOptions().hidesInDock([]))
        #expect(options.wantsBluetooth)
        #expect(!BatteryOptions(selection: [BatteryChoice(mac)]).wantsBluetooth)
    }

    @Test func selectionSurvivesCodingWithoutAddress() throws {
        let options = BatteryOptions(selection: [BatteryChoice(mouse)])
        let data = try JSONEncoder().encode(options)
        #expect(!String(decoding: data, as: UTF8.self).contains("aabbccddee01"))
        #expect(try JSONDecoder().decode(BatteryOptions.self, from: data) == options)
    }

    @Test func profileReadsConnectedDevices() {
        let json = """
        {"SPBluetoothDataType":[{"device_connected":[
          {"MX Ergo S":{"device_address":"AA:BB:CC:DD:EE:01","device_minorType":"Mouse","device_batteryLevelMain":"55%"}},
          {"Buds":{"device_address":"AA:BB:CC:DD:EE:02","device_minorType":"Headset",
            "device_batteryLevelLeft":"70%","device_batteryLevelRight":"60%","device_batteryLevelCase":"10%"}},
          {"Phone":{"device_address":"AA:BB:CC:DD:EE:03"}}
        ],"device_not_connected":[{"Old":{"device_address":"AA:BB:CC:DD:EE:04","device_minorType":"Mouse"}}]}]}
        """
        let devices = BluetoothProfile.devices(json: Data(json.utf8))
        #expect(devices.map(\.name) == ["MX Ergo S", "Buds"])
        #expect(devices.map(\.percent) == [55, 60])
        #expect(devices.map(\.kind) == [.mouse, .headphones])
        #expect(devices.first?.id == "aabbccddee01")
    }

    @Test func hiddenItemsKeepTheirPlaces() {
        let all = ["a", "x", "b"]
        #expect(HiddenItems.storedIndex(forVisible: 0, in: all, hidden: ["x"]) == 0)
        #expect(HiddenItems.storedIndex(forVisible: 1, in: all, hidden: ["x"]) == 2)
        #expect(HiddenItems.storedIndex(forVisible: 2, in: all, hidden: ["x"]) == 3)
    }
}
