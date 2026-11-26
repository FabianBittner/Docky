import AppKit
import ColorSync

extension NSScreen {
    /// Bleibt über Neustarts und erneutes Anschließen gleich.
    var identifier: String {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let number = (deviceDescription[key] as? NSNumber)?.uint32Value ?? 0
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else {
            return String(number)
        }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
