import Foundation

/// The four Keychain operations the one credential item needs, stated without `Security`.
///
/// The app's implementation is a thin wrapper over `SecItem*`
/// (`Sources/HidApp/BrokerTokenKeychain.swift`); the tests use an in-memory double that can fail a
/// single operation on demand. That double is the only place the `C5` promise can be *observed*:
/// what a failed `add` does to an item that already exists is exactly what the shipped
/// delete-then-add store got wrong.
///
/// Platform status codes never leave this layer as anything but `BrokerSetupStoreError.unavailable`.
public protocol BrokerCredentialItemBackend: Sendable {

    /// Replace the payload of the existing item in **one** operation.
    ///
    /// Returns `false` when the store holds no such item (`errSecItemNotFound`). Every other failure
    /// throws, and a failed update leaves the stored payload byte-identical — `C5` is built on that
    /// property, so an implementation that cannot guarantee it must not report `false`.
    func update(payload: Data) throws -> Bool

    /// Create the item. Throws on failure; a failure leaves any existing item untouched.
    func add(payload: Data) throws

    /// The stored payload, or `nil` when there is no item.
    func copyPayload() throws -> Data?

    /// Remove the item. Removing an absent item is success — `errSecItemNotFound` is not a fault.
    func delete() throws
}

/// The one atomic credential item: origin and token together, `v1\n<origin>\n<token>` (§2.3).
///
/// `write` is **one** operation: `update` when the item exists, `add` when it does not. There is no
/// delete on the save path, so there is no window in which the previous credential is gone — which
/// is what `C5` promises ("one atomic write per save; a failed write leaves the previous item
/// byte-identical", delta §2.3 / `T41`) and what the inline copy
/// `Couldn't save the settings. Nothing changed.` claims to the owner.
///
/// The staging split (a token-only item plus the origin in the defaults system) is superseded and is
/// **not** migrated: no signed install exists, and a silent launch-time deletion would be an
/// unsanctioned destructive action (checklist R5). An old item on a device is an owner observation,
/// not code.
public struct BrokerCredentialItem: BrokerSetupStore {

    private let backend: any BrokerCredentialItemBackend

    public init(backend: any BrokerCredentialItemBackend) {
        self.backend = backend
    }

    public func read() throws -> BrokerCredential? {
        guard let data = try backend.copyPayload() else { return nil }
        guard let raw = String(data: data, encoding: .utf8) else {
            throw BrokerSetupStoreError.corrupt
        }
        return try Self.decode(raw)
    }

    /// One save **mutates the item at most once**: `update` in place when the item exists (the
    /// common case, and the only case in which there is a previous credential to lose), `add` when
    /// the update probe reports that there is none. The probe mutates nothing, so there is no window
    /// in which the stored credential is gone — which is the whole of `C5`.
    public func write(_ credential: BrokerCredential) throws {
        let payload = Data(Self.encode(credential).utf8)
        if try backend.update(payload: payload) { return }
        try backend.add(payload: payload)
    }

    public func clear() throws {
        try backend.delete()
    }

    // MARK: payload

    /// `v1\n<origin>\n<token>`. The origin cannot contain a newline (validated before the write), so
    /// the token is everything after the second separator.
    public static func encode(_ credential: BrokerCredential) -> String {
        "v1\n\(credential.origin.absoluteString)\n\(credential.token.secretValue)"
    }

    public static func decode(_ raw: String) throws -> BrokerCredential {
        let parts = raw.split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "v1" else { throw BrokerSetupStoreError.corrupt }
        guard let url = URL(string: String(parts[1])) else { throw BrokerSetupStoreError.corrupt }
        switch BrokerTokenRules.parse(String(parts[2])) {
        case .success(let token):
            return BrokerCredential(origin: url, token: token)
        case .failure:
            throw BrokerSetupStoreError.corrupt
        }
    }
}
