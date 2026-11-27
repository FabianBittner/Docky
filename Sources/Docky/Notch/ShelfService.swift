import AppKit
import DockyCore
import Observation

/// Die Ablage der Notch.
@MainActor @Observable
final class ShelfService {
    private(set) var shelf: Shelf
    @ObservationIgnored private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
        shelf = Shelf.load(from: fileURL)
    }

    func change(_ body: (inout Shelf) -> Void) {
        var next = shelf
        body(&next)
        guard next != shelf else { return }
        shelf = next
        try? next.save(to: fileURL)
    }

    /// Öffnet AirDrop; geht das nicht, die Auswahl der Teilen-Dienste.
    static func share(_ urls: [URL], from view: NSView?) {
        guard !urls.isEmpty else { return }
        if let airDrop = NSSharingService(named: .sendViaAirDrop), airDrop.canPerform(withItems: urls) {
            NSApp.activate()
            airDrop.perform(withItems: urls)
        } else if let view {
            NSSharingServicePicker(items: urls).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        } else {
            NSSound.beep()
        }
    }
}
