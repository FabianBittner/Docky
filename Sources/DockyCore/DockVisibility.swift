import Foundation

/// Entscheidet, wann das Dock zu sehen ist. Die Zeit wird von außen hereingereicht.
public struct DockVisibility: Sendable {
    public struct Input: Equatable, Sendable {
        /// Der Zeiger berührt den Rand, an dem das Dock erscheint.
        public var atEdge: Bool
        /// Der Zeiger ist über dem Dock oder direkt daneben.
        public var inKeepArea: Bool
        /// Ein Menü, Popover oder Ziehvorgang hält das Dock offen.
        public var isHeld: Bool
        /// Das Dock darf nicht erscheinen (ausgeschaltet oder Vollbild-App).
        public var isBlocked: Bool
        /// Schwebender Modus: Das Dock bleibt stehen, bis es per Kürzel ausgeblendet wird.
        public var isPersistent: Bool
        /// So lange muss der Zeiger am Rand verweilen.
        public var showDelay: TimeInterval

        public init(
            atEdge: Bool = false,
            inKeepArea: Bool = false,
            isHeld: Bool = false,
            isBlocked: Bool = false,
            isPersistent: Bool = false,
            showDelay: TimeInterval = DockVisibility.showDelay
        ) {
            self.atEdge = atEdge
            self.inKeepArea = inKeepArea
            self.isHeld = isHeld
            self.isBlocked = isBlocked
            self.isPersistent = isPersistent
            self.showDelay = showDelay
        }
    }

    /// Kurzes Verweilen, damit ein Durchqueren des Rands (Monitore übereinander) nichts auslöst.
    public static let showDelay: TimeInterval = 0.1
    /// Länger an Rändern, die man oft überquert: zwischen zwei Bildschirmen und zur Menüleiste.
    public static let longShowDelay: TimeInterval = 0.35
    public static let hideDelay: TimeInterval = 0.4

    public private(set) var isVisible = false
    /// Wann `update` spätestens wieder aufgerufen werden muss.
    public private(set) var nextDeadline: TimeInterval?

    /// Per Kürzel geöffnet: bleibt, bis der Zeiger einmal da war oder das Kürzel erneut kommt.
    private var isPinned = false
    /// Per Kürzel am Rand geschlossen: erst nach Verlassen des Rands wieder einblenden.
    private var isEdgeSuppressed = false
    /// Im schwebenden Modus per Kürzel ausgeblendet.
    private var isUserHidden = false
    /// Verzögerung, mit der die laufende Frist zum Einblenden gesetzt wurde.
    private var pendingDelay: TimeInterval?

    public init() {}

    public mutating func update(_ input: Input, now: TimeInterval) {
        if input.isBlocked {
            hide()
            return
        }
        if input.isPersistent {
            isUserHidden ? hide() : show()
            return
        }
        if !input.atEdge { isEdgeSuppressed = false }

        if isVisible {
            if input.inKeepArea || input.atEdge { isPinned = false }
            if input.isHeld || input.inKeepArea || input.atEdge || isPinned {
                nextDeadline = nil
            } else if let deadline = nextDeadline {
                if now >= deadline { hide() }
            } else {
                nextDeadline = now + Self.hideDelay
            }
        } else {
            if !input.atEdge || isEdgeSuppressed {
                nextDeadline = nil
            } else if let deadline = nextDeadline, pendingDelay == input.showDelay {
                if now >= deadline { show() }
            } else {
                // Neu oder mit anderer Verzögerung: Die Frist beginnt hier.
                nextDeadline = now + input.showDelay
                pendingDelay = input.showDelay
            }
        }
    }

    /// Das Tastenkürzel wurde gedrückt.
    public mutating func toggle(_ input: Input) {
        if input.isBlocked {
            hide()
        } else if isVisible {
            hide()
            isEdgeSuppressed = input.atEdge
            isUserHidden = input.isPersistent
        } else {
            reveal(input)
        }
    }

    /// Zeigt das Dock, auch wenn es vorher ausgeblendet wurde.
    public mutating func reveal(_ input: Input) {
        isUserHidden = false
        isEdgeSuppressed = false
        guard !input.isBlocked else { return }
        show()
        isPinned = !input.atEdge && !input.inKeepArea
    }

    private mutating func show() {
        isVisible = true
        isPinned = false
        nextDeadline = nil
    }

    private mutating func hide() {
        isVisible = false
        isPinned = false
        nextDeadline = nil
    }
}
