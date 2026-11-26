import Foundation
import HidCore
import Security

/// The Security half of the single credential item: the only code in the app that calls `SecItem*`.
///
/// One generic-password item, service `hu.hid.broker`, account `default`, payload
/// `v1\n<origin>\n<token>`:
///
/// * `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` — the item never leaves this iPhone: it is
///   excluded from iCloud Keychain sync and from encrypted-backup restore, and it is unreadable
///   while the device is locked. Every write stamps it, including a replacement, so an item that
///   once carried a weaker class cannot keep it.
/// * `kSecAttrSynchronizable = false` — the same promise stated to the platform, in the query and
///   in the attributes.
/// * A save is **one** `SecItemUpdate` when the item exists and **one** `SecItemAdd` when it does
///   not (`BrokerCredentialItem`); the delete-then-add pair this replaced was two operations, and
///   the first one had already removed the credential when the second failed, so a `C5` failure
///   left no item while the copy said "Nothing changed."
/// * The **UI never reads the secret back**: the only questions `BrokerSetupService` asks are
///   "is there an item" and "what is the origin".
struct SecurityBrokerItemBackend: BrokerCredentialItemBackend {

    private let serviceName: String
    private let accountName: String

    init(service: String, account: String) {
        self.serviceName = service
        self.accountName = account
    }

    /// The identity of the one item. `kSecAttrSynchronizable: false` in a query means "this device's
    /// copy only", which is what makes the app's item and an iCloud-synced one different items.
    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    /// What every write stamps on the item: the payload, the device-only class and — because a
    /// replacement must not inherit anything — the non-synchronisable flag.
    private func writeAttributes(_ payload: Data) -> [String: Any] {
        [
            kSecValueData as String: payload,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
    }

    func update(payload: Data) throws -> Bool {
        let status = SecItemUpdate(baseQuery as CFDictionary, writeAttributes(payload) as CFDictionary)
        switch status {
        case errSecSuccess:
            return true
        case errSecItemNotFound:
            return false
        default:
            // One operation failed as a whole: the previous payload is still there, byte-identical.
            throw BrokerSetupStoreError.unavailable(status)
        }
    }

    func add(payload: Data) throws {
        var attributes = baseQuery
        for (key, value) in writeAttributes(payload) { attributes[key] = value }
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw BrokerSetupStoreError.unavailable(status)
        }
    }

    func copyPayload() throws -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { throw BrokerSetupStoreError.corrupt }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw BrokerSetupStoreError.unavailable(status)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw BrokerSetupStoreError.unavailable(status)
        }
    }
}

/// The one atomic credential item the app ships (`BrokerCredentialItem` over the device-only
/// Keychain). The payload format, the read/write policy and the `C5` guarantee live in `HidCore`,
/// where they are unit-tested; this type only supplies the platform.
struct KeychainBrokerSetupStore: BrokerSetupStore {

    static let service = "hu.hid.broker"
    static let account = "default"

    private let item: BrokerCredentialItem

    init(service: String = KeychainBrokerSetupStore.service,
         account: String = KeychainBrokerSetupStore.account) {
        self.item = BrokerCredentialItem(
            backend: SecurityBrokerItemBackend(service: service, account: account)
        )
    }

    func read() throws -> BrokerCredential? { try item.read() }

    func write(_ credential: BrokerCredential) throws { try item.write(credential) }

    func clear() throws { try item.clear() }
}

/// The runtime view of the same single item, split into the two protocols `BrokerSession` speaks.
/// Both read the **one** item: there is no second store and no `UserDefaults` copy.
struct KeychainBrokerTokenStore: BrokerTokenStore {

    private let setups: KeychainBrokerSetupStore

    init(service: String = KeychainBrokerSetupStore.service,
         account: String = KeychainBrokerSetupStore.account) {
        self.setups = KeychainBrokerSetupStore(service: service, account: account)
    }

    func read() throws -> BrokerToken? {
        do {
            return try setups.read()?.token
        } catch BrokerSetupStoreError.unavailable(let status) {
            throw BrokerTokenError.storeUnavailable(status)
        } catch {
            throw BrokerTokenError.invalid(.containsNonASCII)
        }
    }

    func write(_ token: BrokerToken) throws {
        // A token-only write is a bug in this model: origin and token are one item, written
        // together. Fail closed instead of inventing an origin.
        throw BrokerTokenError.invalid(.empty)
    }

    func clear() throws {
        do {
            try setups.clear()
        } catch BrokerSetupStoreError.unavailable(let status) {
            throw BrokerTokenError.storeUnavailable(status)
        } catch {
            throw BrokerTokenError.storeUnavailable(errSecInternalError)
        }
    }
}

/// The non-secret half of the same item, for the screen that shows the address again.
struct KeychainBrokerOriginStore: BrokerOriginStore {

    private let setups: KeychainBrokerSetupStore

    init(service: String = KeychainBrokerSetupStore.service,
         account: String = KeychainBrokerSetupStore.account) {
        self.setups = KeychainBrokerSetupStore(service: service, account: account)
    }

    func read() -> URL? {
        let stored: BrokerCredential? = try? setups.read()
        return stored?.origin
    }

    func write(_ url: URL) {
        // Never written alone: see `KeychainBrokerTokenStore.write`.
    }

    func clear() {
        try? setups.clear()
    }
}
