import DockyCore
import Foundation
import Observation

/// Misst Prozessor, Speicher, Netz und Platte über öffentliche Schnittstellen ohne Root; nur die
/// Grad-Werte kommen aus einer privaten, siehe `ChipSensors`.
/// Läuft nur, solange ein System-Widget zu sehen ist.
@MainActor @Observable
final class SystemMonitor {
    private static let interval: TimeInterval = 2

    private(set) var cpu = SampleHistory()
    private(set) var ram = SampleHistory()
    private(set) var memoryUsed: Double = 0
    private(set) var down = SampleHistory()
    private(set) var up = SampleHistory()
    private(set) var diskFree: Double = 0
    private(set) var diskTotal: Double = 0
    private(set) var thermal = ProcessInfo.ThermalState.nominal
    private(set) var thermalHistory = SampleHistory()
    /// Chiptemperatur in °C, `nil` ohne lesbare Sensoren.
    private(set) var celsius: Double?
    private(set) var celsiusHistory = SampleHistory()

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var ticks: CPUTicks?
    @ObservationIgnored private var interfaces: (bytes: [String: InterfaceBytes], time: TimeInterval)?
    @ObservationIgnored private let sensors = ChipSensors()
    @ObservationIgnored private var readingTemperature = false
    @ObservationIgnored private var diskSampled: TimeInterval = -1000

    func start() {
        guard timer == nil else { return }
        // Zähler von vor der Pause ergäben einen Mittelwert über die ganze Pause.
        ticks = Self.readTicks()
        interfaces = (Self.readInterfaces(), ProcessInfo.processInfo.systemUptime)
        sampleLevels()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        if let now = Self.readTicks() {
            if let ticks, let usage = now.usage(since: ticks) { cpu.append(usage) }
            ticks = now
        }
        let time = ProcessInfo.processInfo.systemUptime
        let bytes = Self.readInterfaces()
        if let interfaces {
            let rate = NetworkRate.between(interfaces.bytes, bytes, seconds: time - interfaces.time)
            down.append(rate.down)
            up.append(rate.up)
        }
        interfaces = (bytes, time)
        sampleLevels()
    }

    /// Werte, die keinen Vergleich mit früher brauchen.
    private func sampleLevels() {
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        if let used = Self.readMemoryUsed() {
            memoryUsed = used
            ram.append(min(used / total, 1))
        }
        thermal = ProcessInfo.processInfo.thermalState
        thermalHistory.append(Double(thermal.rawValue) / 3)
        sampleTemperature()
        let time = ProcessInfo.processInfo.systemUptime
        // Der freie Platz ändert sich langsam und ist teurer zu erfragen.
        if time - diskSampled >= 30 {
            diskSampled = time
            let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
            if let values = try? URL(filePath: "/").resourceValues(forKeys: keys) {
                diskFree = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
                diskTotal = Double(values.volumeTotalCapacity ?? 0)
            }
        }
    }

    private func sampleTemperature() {
        guard !readingTemperature else { return }
        readingTemperature = true
        Task {
            let value = await sensors.chipTemperature()
            readingTemperature = false
            celsius = value
            if let value { celsiusHistory.append(ChipTemperature.level(value)) }
        }
    }

    private static func readTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let (user, system, idle, nice) = info.cpu_ticks
        return CPUTicks(busy: user &+ system &+ nice, idle: idle)
    }

    /// Einmal geholt, weil jeder Aufruf eine neue Referenz anlegt.
    private static let host = mach_host_self()

    /// Wie „Verwendeter Speicher“ in der Aktivitätsanzeige: App-Speicher, reserviert, komprimiert.
    private static func readMemoryUsed() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = Int64(info.internal_page_count) - Int64(info.purgeable_count)
            + Int64(info.wire_count) + Int64(info.compressor_page_count)
        return Double(max(pages, 0)) * Double(getpagesize())
    }

    /// Nur die eingebauten und angesteckten Schnittstellen („en“), sonst zählte ein VPN doppelt.
    private static func readInterfaces() -> [String: InterfaceBytes] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [:] }
        defer { freeifaddrs(list) }
        var result: [String: InterfaceBytes] = [:]
        var next = list
        while let interface = next?.pointee {
            next = interface.ifa_next
            guard interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self).pointee
            else { continue }
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en") else { continue }
            result[name] = InterfaceBytes(received: data.ifi_ibytes, sent: data.ifi_obytes)
        }
        return result
    }
}

/// Die größten Verbraucher, nur während die Einzelheiten offen sind.
@MainActor @Observable
final class TopProcesses {
    private(set) var processes: [ProcessUsage] = []

    func run(metric: SystemMetric) async {
        while !Task.isCancelled {
            let output = await Task.detached { Self.ps() }.value
            processes = ProcessUsage.top(ProcessUsage.parse(output), by: metric)
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private nonisolated static func ps() -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(filePath: "/bin/ps")
        process.arguments = ["-Aceo", "pcpu=,rss=,comm="]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
