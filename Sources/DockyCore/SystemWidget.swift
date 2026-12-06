import CoreGraphics
import Foundation

public enum SystemMetric: String, Codable, CaseIterable, Sendable {
    case cpu, ram, network, disk, temperature

    /// Die passende Ansicht der Aktivitätsanzeige: CPU, Speicher, Energie, Festplatte, Netzwerk,
    /// von 0 gezählt. Für die Temperatur gibt es keine, dort die Prozessorlast.
    public var activityTab: Int {
        switch self {
        case .cpu, .temperature: 0
        case .ram: 1
        case .disk: 3
        case .network: 4
        }
    }
}

public enum SystemStyle: String, Codable, CaseIterable, Sendable {
    case value, graph

    public var widthFactor: CGFloat { self == .value ? WidgetWidth.square : WidgetWidth.wide }
}

public struct SystemOptions: Codable, Equatable, Sendable {
    public var metric: SystemMetric
    public var style: SystemStyle

    public init(metric: SystemMetric = .cpu, style: SystemStyle = .value) {
        self.metric = metric
        self.style = style
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SystemOptions()
        self.init(metric: c.tolerant(.metric, d.metric), style: c.tolerant(.style, d.style))
    }
}

/// Zähler der Prozessorzeit seit dem Start.
public struct CPUTicks: Equatable, Sendable {
    public var busy: UInt32
    public var idle: UInt32

    public init(busy: UInt32, idle: UInt32) {
        self.busy = busy
        self.idle = idle
    }

    /// Auslastung zwischen 0 und 1 seit `previous`. Die Zähler dürfen überlaufen.
    public func usage(since previous: CPUTicks) -> Double? {
        let busy = Double(self.busy &- previous.busy)
        let total = busy + Double(idle &- previous.idle)
        return total > 0 ? busy / total : nil
    }
}

/// Übertragene Bytes einer Netzwerkschnittstelle; macOS zählt hier mit 32 Bit.
public struct InterfaceBytes: Equatable, Sendable {
    public var received: UInt32
    public var sent: UInt32

    public init(received: UInt32, sent: UInt32) {
        self.received = received
        self.sent = sent
    }
}

public struct NetworkRate: Equatable, Sendable {
    /// Bytes je Sekunde.
    public var down: Double
    public var up: Double

    public init(down: Double = 0, up: Double = 0) {
        self.down = down
        self.up = up
    }

    public static func between(
        _ previous: [String: InterfaceBytes], _ current: [String: InterfaceBytes],
        seconds: Double
    ) -> NetworkRate {
        guard seconds > 0 else { return NetworkRate() }
        var down = 0.0
        var up = 0.0
        // Ein Sprung um mehr als die halbe Zählerweite ist ein zurückgesetzter Zähler.
        func delta(_ new: UInt32, _ old: UInt32) -> Double {
            let difference = new &- old
            return difference > UInt32.max / 2 ? 0 : Double(difference)
        }
        for (name, now) in current {
            guard let before = previous[name] else { continue }
            down += delta(now.received, before.received)
            up += delta(now.sent, before.sent)
        }
        return NetworkRate(down: down / seconds, up: up / seconds)
    }
}

/// Die letzten Messwerte für die Verlaufsgrafik.
public struct SampleHistory: Equatable, Sendable {
    public static let capacity = 60
    public private(set) var values: [Double] = []

    public init() {}

    public mutating func append(_ value: Double) {
        values.append(value)
        if values.count > Self.capacity { values.removeFirst(values.count - Self.capacity) }
    }
}

public enum ByteText {
    /// Kurz und mit 1000er-Schritten wie im Finder, z. B. „1,2 MB“.
    public static func string(_ bytes: Double, locale: Locale = .current) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = max(bytes, 0)
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        let digits = unit == 0 || value >= 99.95 ? 0 : 1
        return String(format: "%.\(digits)f", locale: locale, value) + " " + units[unit]
    }
}

/// Eine Zeile aus `ps`.
public struct ProcessUsage: Equatable, Sendable {
    public var name: String
    /// Prozent eines Kerns, kann über 100 liegen.
    public var cpu: Double
    public var memoryBytes: Double

    public init(name: String, cpu: Double, memoryBytes: Double) {
        self.name = name
        self.cpu = cpu
        self.memoryBytes = memoryBytes
    }

    /// Liest die Ausgabe von `ps -Aceo pcpu=,rss=,comm=`; der Speicher steht dort in KiB.
    public static func parse(_ output: String) -> [ProcessUsage] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count == 3,
                  // Je nach Spracheinstellung mit Komma.
                  let cpu = Double(parts[0].replacingOccurrences(of: ",", with: ".")),
                  let kilobytes = Double(parts[1])
            else { return nil }
            return ProcessUsage(
                name: parts[2].trimmingCharacters(in: .whitespaces),
                cpu: cpu, memoryBytes: kilobytes * 1024
            )
        }
    }

    public static func top(_ processes: [ProcessUsage], by metric: SystemMetric, count: Int = 3) -> [ProcessUsage] {
        Array(processes.sorted {
            metric == .ram ? $0.memoryBytes > $1.memoryBytes : $0.cpu > $1.cpu
        }.prefix(count))
    }
}
