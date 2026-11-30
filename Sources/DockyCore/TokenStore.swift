import Foundation

/// Der Aufbewahrungsort eines geheimen Tokens. Er gehört nie in das Dokument, eine Datei oder
/// ein Protokoll.
public protocol TokenStore: Sendable {
    /// - Parameter allowsInteraction: Nur auf Wunsch des Benutzers darf das System nachfragen.
    func read(allowsInteraction: Bool) -> TokenRead
    /// Ersetzt einen vorhandenen Token.
    func save(_ token: String) throws
    /// Ohne Eintrag geschieht nichts.
    func delete() throws
}

public enum TokenRead: Equatable, Sendable {
    case token(String)
    case missing
    /// Vorhanden oder nicht lesbar, aber ohne Zustimmung des Benutzers nicht zu haben.
    case locked
}

/// Was über den Token bekannt ist, ohne ihn zu nennen.
public enum TokenState: Equatable, Sendable {
    /// Noch nicht gelesen.
    case unread
    case missing
    case locked
    case available

    public init(_ read: TokenRead) {
        self = switch read {
        case .token: .available
        case .missing: .missing
        case .locked: .locked
        }
    }
}

public enum GitHubToken {
    /// Die bereinigte Eingabe, wenn sie ein Fine-grained Token sein kann. Klassische Tokens
    /// haben zu weite Rechte und werden nicht angenommen.
    public static func normalized(_ input: String) -> String? {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.wholeMatch(of: /github_pat_[A-Za-z0-9_]{20,255}/) != nil else { return nil }
        return token
    }
}
