import DockyCore
import Foundation
import Security

/// Der Token im Anmelde-Schlüsselbund, nur auf diesem Mac.
///
/// Der Zugriff ist an die Signatur der App gebunden. Nach einem Neubau mit Ad-hoc-Signatur fragt
/// macOS deshalb erneut; ohne Wunsch des Benutzers wird dieser Dialog unterdrückt.
struct KeychainTokenStore: TokenStore {
    struct Failure: Error {
        let status: OSStatus
    }

    private let service: String
    private let label: String
    private let account = "token"
    /// Die Unterdrückung von Dialogen gilt für den ganzen Prozess.
    private static let lock = NSLock()

    init(service: String = "local.docky.Docky.github", label: String = "Docky GitHub Token") {
        self.service = service
        self.label = label
    }

    private var query: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: false,
        ]
    }

    func read(allowsInteraction: Bool) -> TokenRead {
        Self.lock.withLock {
            var query = query
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var wasAllowed: DarwinBoolean = true
            if !allowsInteraction {
                // Veraltet, aber der einzige Weg: Der Zugriffsdialog des dateibasierten
                // Schlüsselbunds beachtet `kSecUseAuthenticationUI` nicht. Öffentliche API.
                SecKeychainGetUserInteractionAllowed(&wasAllowed)
                // Lässt er sich nicht unterdrücken, wird gar nicht erst gelesen.
                guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else { return .locked }
            }
            defer {
                if !allowsInteraction { SecKeychainSetUserInteractionAllowed(wasAllowed.boolValue) }
            }
            var result: CFTypeRef?
            switch SecItemCopyMatching(query as CFDictionary, &result) {
            case errSecSuccess:
                guard let data = result as? Data, let token = String(data: data, encoding: .utf8),
                      !token.isEmpty
                else { return .missing }
                return .token(token)
            case errSecItemNotFound:
                return .missing
            default:
                return .locked
            }
        }
    }

    func save(_ token: String) throws {
        // Neu anlegen statt ändern: So gehört der Eintrag der laufenden Fassung der App.
        try delete()
        try Self.lock.withLock {
            var item = query
            item[kSecValueData] = Data(token.utf8)
            item[kSecAttrLabel] = label
            let status = SecItemAdd(item as CFDictionary, nil)
            guard status == errSecSuccess else { throw Failure(status: status) }
        }
    }

    func delete() throws {
        try Self.lock.withLock {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw Failure(status: status)
            }
        }
    }
}
