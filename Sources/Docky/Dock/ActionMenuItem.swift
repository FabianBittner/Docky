import AppKit

/// Menüeintrag, der eine Closure ausführt.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ key: String.LocalizationValue, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: String(localized: key, bundle: .docky), action: #selector(run), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
