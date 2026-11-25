import Foundation
import HidCore
import Security

/// Device-only Keychain store for the static broker token (ADR §11, personal-sideload scope).
///
/// Why the Keychain and not `UserDefaults` or the bundle:
///
/// * `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` — the item never leaves this iPhone. It is
///   excluded from iCloud Keychain sync and from encrypted-backup restore onto another device,
///   and it is unreadable while the device is locked.
/// * The item is scoped to **this one client** by `service` (it carries the bundle id) and
///   `account`. There is no shared production key and no other app on the device can read it.
/// * Nothing is compiled in: the repository, the built `.app` and `MANIFEST.sha256` contain no
///   token. The value is entered once by the owner in Settings, written straight here and
///   never read back into any screen, diagnostic or log.
struct KeychainBrokerTokenStore: BrokerTokenStore {

    static let defaultService = "com.hid.translator.Hid.broker-token"
    static let defaultAccount = "broker"

    private let service: String
    private let account: String

    init(service: String = KeychainBrokerTokenStore.defaultService,
         account: String = KeychainBrokerTokenStore.defaultAccount) {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func read() throws -> BrokerToken? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data, let raw = String(data: data, encoding: .utf8) else {
                throw BrokerTokenError.invalid(.containsNonASCII)
            }
            switch BrokerTokenRules.parse(raw) {
            case .success(let token):
                return token
            case .failure(let reason):
                throw BrokerTokenError.invalid(reason)
            }
        case errSecItemNotFound:
            return nil
        default:
            throw BrokerTokenError.storeUnavailable(status)
        }
    }

    func write(_ token: BrokerToken) throws {
        // Delete-then-add rather than update: an item that already existed with a weaker
        // accessibility class must not survive with it inherited.
        SecItemDelete(baseQuery as CFDictionary)

        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(token.secretValue.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw BrokerTokenError.storeUnavailable(status)
        }
    }

    func clear() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BrokerTokenError.storeUnavailable(status)
        }
    }
}

/// Non-secret configuration: the broker origin the owner enters in Settings.
///
/// `UserDefaults` is the right store here — an origin is not a credential, and the privacy
/// manifest declares `NSPrivacyAccessedAPICategoryUserDefaults` for exactly this. The bearer
/// token never goes here: it is Keychain-only (`KeychainBrokerTokenStore`).
///
/// `@unchecked Sendable` for the same reason the old install store used it: `UserDefaults` is
/// a thread-safe class reference, not a `Sendable` value, and this store only forwards to it.
final class UserDefaultsBrokerOriginStore: BrokerOriginStore, @unchecked Sendable {

    static let key = "hid.broker.origin"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func read() -> URL? {
        guard let raw = defaults.string(forKey: Self.key) else { return nil }
        switch BrokerOriginRules.parse(raw) {
        case .success(let url):
            return url
        case .failure:
            // A stored value that no longer passes the rules is treated as "not configured"
            // rather than repaired: the app falls back to the fail-closed placeholder.
            return nil
        }
    }

    func write(_ url: URL) {
        defaults.set(url.absoluteString, forKey: Self.key)
    }

    func clear() {
        defaults.removeObject(forKey: Self.key)
    }
}
