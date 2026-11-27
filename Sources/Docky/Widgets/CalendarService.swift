import AppKit
import DockyCore
import EventKit
import Observation

/// Termine aus dem Kalender von macOS. Gefragt wird nur auf ausdrücklichen Wunsch.
@MainActor @Observable
final class CalendarService {
    enum Access: Equatable { case unknown, granted, denied }

    struct Source: Identifiable, Equatable {
        let id: String
        let title: String
        let account: String
        let color: RGBA
    }

    private(set) var access: Access
    private(set) var events: [CalendarEvent] = []
    private(set) var calendars: [Source] = []

    @ObservationIgnored private lazy var store = EKEventStore()
    @ObservationIgnored private var loadedAt = Date.distantPast
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        access = Self.currentAccess()
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .unknown
        default: .denied
        }
    }

    /// Fragt beim ersten Mal um Erlaubnis, danach führen die Systemeinstellungen weiter.
    func requestAccess() {
        guard Self.currentAccess() == .unknown else {
            if Self.currentAccess() == .denied,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        // Ohne Begründung im Info.plist (z. B. `swift run`) würde macOS die App beenden.
        guard Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") != nil else { return }
        Task {
            _ = try? await store.requestFullAccessToEvents()
            refresh(force: true)
        }
    }

    func refresh(force: Bool = false) {
        let current = Self.currentAccess()
        if access != current { access = current }
        guard current == .granted else {
            if !events.isEmpty { events = [] }
            return
        }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: .EKEventStoreChanged, object: store, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh(force: true) }
            }
        }
        let now = Date()
        guard force || now.timeIntervalSince(loadedAt) > 60 else { return }
        loadedAt = now
        let sources = store.calendars(for: .event).map { calendar in
            Source(
                id: calendar.calendarIdentifier, title: calendar.title,
                account: calendar.source?.title ?? "", color: Self.color(calendar.cgColor)
            )
        }.sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        if calendars != sources { calendars = sources }
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .day, value: 14, to: start) ?? now
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let loaded = store.events(matching: predicate).map { event in
            CalendarEvent(
                id: "\(event.eventIdentifier ?? "")-\(event.startDate.timeIntervalSince1970)",
                title: event.title ?? "", start: event.startDate, end: event.endDate,
                isAllDay: event.isAllDay, calendarID: event.calendar.calendarIdentifier,
                color: Self.color(event.calendar.cgColor)
            )
        }
        if events != loaded { events = loaded }
    }

    private static func color(_ color: CGColor?) -> RGBA {
        guard let color, let converted = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else {
            return RGBA(hex: 0x3478F6)
        }
        return RGBA(converted.redComponent, converted.greenComponent, converted.blueComponent)
    }

    func openCalendarApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
