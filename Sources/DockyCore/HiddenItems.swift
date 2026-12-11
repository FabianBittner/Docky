/// Rechnet zwischen den sichtbaren und den gespeicherten Plätzen einer Leiste um, wenn Einträge
/// gerade ausgeblendet sind.
public enum HiddenItems {
    /// Wo etwas einzufügen ist, das vor dem sichtbaren Eintrag `index` landen soll.
    public static func storedIndex<ID: Hashable>(forVisible index: Int, in all: [ID], hidden: Set<ID>) -> Int {
        let visible = all.filter { !hidden.contains($0) }
        guard index < visible.count else { return all.count }
        return all.firstIndex(of: visible[max(index, 0)]) ?? all.count
    }
}
