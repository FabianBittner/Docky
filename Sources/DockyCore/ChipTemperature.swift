/// Die Temperatur des Chips aus den Messwerten seiner Sensoren.
public enum ChipTemperature {
    /// Was außerhalb liegt, ist kein Messwert; manche Sensoren melden etwa −9201.
    static let plausible = 1.0...130.0

    /// Der wärmste Sensor auf dem Chip („tdie“) in °C; `nil`, wenn keiner brauchbar ist. Akku,
    /// SSD und Spannungswandler zählen nicht.
    public static func hottest(_ sensors: [(name: String, celsius: Double)]) -> Double? {
        sensors
            .filter { $0.name.lowercased().contains("tdie") && plausible.contains($0.celsius) }
            .map(\.celsius)
            .max()
    }

    /// Füllstand für Ring und Grafik: 100 °C sind voll.
    public static func level(_ celsius: Double) -> Double {
        min(max(celsius / 100, 0), 1)
    }
}
