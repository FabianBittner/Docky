import Foundation

/// Liest die Textfelder aus einer `.DS_Store`-Datei.
///
/// Das Format ist nicht dokumentiert. Docky braucht es nur für „Zurücklegen“: Der Finder merkt
/// sich dort für Dateien im Papierkorb den alten Ort (`ptbL`) und Namen (`ptbN`), und eine
/// öffentliche Schnittstelle dafür gibt es nicht. Gelesen wird nur; Unverständliches führt zu
/// einem Fehler und damit dazu, dass „Zurücklegen“ nicht angeboten wird.
public enum DSStore {
    public struct Invalid: Error {}

    /// Je Dateiname die Textfelder nach ihrer vierstelligen Kennung.
    public static func strings(in data: Data) throws -> [String: [String: String]] {
        var reader = Reader(data: [UInt8](data))
        guard try reader.uint32() == 1, try reader.fourCC() == "Bud1" else { throw Invalid() }
        let rootOffset = Int(try reader.uint32())

        // Verzeichnis der Blöcke. Alle Angaben zählen ab Byte 4.
        reader.position = rootOffset + 4
        let count = Int(try reader.uint32())
        guard count > 0, count < 100_000 else { throw Invalid() }
        _ = try reader.uint32()
        var addresses: [UInt32] = []
        for _ in 0..<count { addresses.append(try reader.uint32()) }
        // Die Tabelle ist auf Vielfache von 256 aufgefüllt.
        reader.position += (255 - (count + 255) % 256) * 4

        func offset(of block: Int) throws -> Int {
            guard addresses.indices.contains(block) else { throw Invalid() }
            return Int(addresses[block] & ~0x1F) + 4
        }

        var tree: Int?
        for _ in 0..<(try reader.uint32()) {
            let length = Int(try reader.byte())
            let name = String(decoding: try reader.bytes(length), as: UTF8.self)
            let block = Int(try reader.uint32())
            if name == "DSDB" { tree = block }
        }
        guard let tree else { throw Invalid() }
        reader.position = try offset(of: tree)
        let rootNode = Int(try reader.uint32())

        var result: [String: [String: String]] = [:]
        var visited: Set<Int> = []
        func walk(_ node: Int) throws {
            // Gegen Kreise in kaputten Dateien.
            guard visited.insert(node).inserted else { throw Invalid() }
            reader.position = try offset(of: node)
            let rightmost = Int(try reader.uint32())
            let records = try reader.uint32()
            for _ in 0..<records {
                if rightmost != 0 {
                    let child = Int(try reader.uint32())
                    let position = reader.position
                    try walk(child)
                    reader.position = position
                }
                let (name, id, value) = try reader.record()
                if let value { result[name, default: [:]][id] = value }
            }
            if rightmost != 0 { try walk(rightmost) }
        }
        try walk(rootNode)
        return result
    }

    private struct Reader {
        let data: [UInt8]
        var position = 0

        mutating func bytes(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count >= 0, position >= 0, position + count <= data.count else { throw Invalid() }
            defer { position += count }
            return data[position..<position + count]
        }

        mutating func byte() throws -> UInt8 { try bytes(1).first! }

        mutating func uint32() throws -> UInt32 {
            try bytes(4).reduce(0) { $0 << 8 | UInt32($1) }
        }

        mutating func fourCC() throws -> String {
            String(decoding: try bytes(4), as: UTF8.self)
        }

        mutating func utf16(_ characters: Int) throws -> String {
            guard characters >= 0, characters <= data.count / 2 else { throw Invalid() }
            let raw = Array(try bytes(characters * 2))
            let units = stride(from: 0, to: raw.count, by: 2)
                .map { UInt16(raw[$0]) << 8 | UInt16(raw[$0 + 1]) }
            return String(decoding: units, as: UTF16.self)
        }

        /// Dateiname, Kennung und – nur bei Textfeldern – der Wert.
        mutating func record() throws -> (String, String, String?) {
            let name = try utf16(Int(try uint32()))
            let id = try fourCC()
            switch try fourCC() {
            case "bool": _ = try bytes(1)
            case "long", "shor", "type": _ = try bytes(4)
            case "comp", "dutc": _ = try bytes(8)
            case "blob": _ = try bytes(Int(try uint32()))
            case "ustr": return (name, id, try utf16(Int(try uint32())))
            default: throw Invalid()
            }
            return (name, id, nil)
        }
    }
}
