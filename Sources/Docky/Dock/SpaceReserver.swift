import AppKit
import ApplicationServices
import DockyCore

/// Hält Fenster anderer Apps aus den Streifen heraus, die Leisten mit „Platz reservieren“
/// beanspruchen. Dafür liest und setzt Docky Fensterrahmen über die Bedienungshilfen; ohne
/// Berechtigung tut es nichts.
@MainActor
final class SpaceReserver {
    /// Ein Bildschirm mit den Streifen seiner Leisten, in Cocoa-Koordinaten.
    struct Zone: Sendable {
        var visible: CGRect
        var allowed: CGRect
    }

    private let zones: @MainActor () -> [Zone]
    private let worker = Worker()
    private var timer: Timer?

    init(zones: @escaping @MainActor () -> [Zone]) {
        self.zones = zones
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Fragt die Berechtigung an; nur auf Wunsch des Benutzers (Schalter in den Einstellungen).
    static func requestAccess() {
        // Der Name der Konstante ist in Swift 6 nicht nebenläufig sicher, deshalb als Text.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        // Beim Ziehen eines Fensters nicht eingreifen, es springt sonst unter dem Zeiger.
        guard NSEvent.pressedMouseButtons == 0, Self.isTrusted else { return }
        let zones = zones()
        guard !zones.isEmpty, let primary = NSScreen.screens.first else { return }
        worker.run(zones: zones, primaryHeight: primary.frame.height, ownPID: ProcessInfo.processInfo.processIdentifier)
    }
}

private final class Worker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.docky.Docky.space-reserver", qos: .utility)
    private var isRunning = false
    /// Wie oft ein Fenster schon vergeblich auf denselben Rahmen gesetzt wurde.
    private var attempts: [CFHashCode: (target: CGRect, count: Int)] = [:]

    func run(zones: [SpaceReserver.Zone], primaryHeight: CGFloat, ownPID: pid_t) {
        // Ein hängender Durchlauf darf sich nicht stauen.
        let proceed: Bool = queue.sync { !isRunning }
        guard proceed else { return }
        let pids = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != ownPID }
            .map(\.processIdentifier)
        queue.async { [self] in
            isRunning = true
            defer { isRunning = false }
            for pid in pids { fit(pid: pid, zones: zones, primaryHeight: primaryHeight) }
        }
    }

    private func fit(pid: pid_t, zones: [SpaceReserver.Zone], primaryHeight: CGFloat) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let windows: [AXUIElement] = attribute(app, kAXWindowsAttribute) else { return }
        for window in windows {
            guard (attribute(window, kAXSubroleAttribute) as String?) == kAXStandardWindowSubrole,
                  (attribute(window, kAXMinimizedAttribute) as Bool?) != true,
                  (attribute(window, "AXFullScreen") as Bool?) != true,
                  let origin = point(window, kAXPositionAttribute),
                  let size = size(window, kAXSizeAttribute)
            else { continue }
            let frame = CGRect(x: origin.x, y: primaryHeight - origin.y - size.height, width: size.width, height: size.height)
            let hash = CFHash(window)
            let zone = zones.first { $0.visible.contains(CGPoint(x: frame.midX, y: frame.midY)) }
            guard let zone, let target = SpaceReservation.fit(frame, allowed: zone.allowed, visible: zone.visible) else {
                attempts[hash] = nil
                continue
            }
            // Gibt die App den Rahmen nicht her, nicht endlos weiter versuchen.
            if let last = attempts[hash], last.target == target, last.count >= 3 { continue }
            attempts[hash] = (target, (attempts[hash]?.target == target ? attempts[hash]?.count ?? 0 : 0) + 1)
            var settable: DarwinBoolean = false
            guard AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &settable) == .success, settable.boolValue
            else { continue }
            let newOrigin = CGPoint(x: target.minX, y: primaryHeight - target.maxY)
            if newOrigin != origin { set(window, kAXPositionAttribute, newOrigin) }
            set(window, kAXSizeAttribute, target.size)
        }
        if attempts.count > 500 { attempts = [:] }
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private func point(_ element: AXUIElement, _ name: String) -> CGPoint? {
        guard let value: AXValue = attribute(element, name) else { return nil }
        var result = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &result) ? result : nil
    }

    private func size(_ element: AXUIElement, _ name: String) -> CGSize? {
        guard let value: AXValue = attribute(element, name) else { return nil }
        var result = CGSize.zero
        return AXValueGetValue(value, .cgSize, &result) ? result : nil
    }

    private func set(_ element: AXUIElement, _ name: String, _ point: CGPoint) {
        var point = point
        if let value = AXValueCreate(.cgPoint, &point) { AXUIElementSetAttributeValue(element, name as CFString, value) }
    }

    private func set(_ element: AXUIElement, _ name: String, _ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(element, name as CFString, value) }
    }
}
