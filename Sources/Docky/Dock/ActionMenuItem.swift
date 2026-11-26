import AppKit

/// Menüeintrag, der eine Closure ausführt.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    convenience init(_ key: String.LocalizationValue, handler: @escaping () -> Void) {
        self.init(title: String(localized: key, bundle: .docky), handler: handler)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
