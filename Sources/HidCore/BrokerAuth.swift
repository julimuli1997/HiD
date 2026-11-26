import Foundation

/// The static bearer credential this client presents to its own broker.
///
/// **Scope: personal sideload only** (ADR-001 §11, owner override of 2026-11-24). One token
/// per install of `com.hid.translator.Hid`, issued out of band by the owner's broker; there is
/// no shared production key, no session minting and no second credential path.
///
/// The value is *never* part of the repository, the built bundle or `MANIFEST.sha256`, never
/// written to `UserDefaults`, and never logged: `CustomStringConvertible` and
/// `CustomDebugStringConvertible` are both redacted so an accidental string interpolation in a
/// log line, an error message or a diagnostics event cannot leak it.
public struct BrokerToken: Sendable, Equatable, Hashable,
                          CustomStringConvertible, CustomDebugStringConvertible {

    /// The raw value. **Only** for the `Authorization` header built by
    /// `BrokerTokenRules.authorizationValue(for:)`. Do not log it, print it, persist it in
    /// `UserDefaults`, put it in a URL/query string or interpolate it into an error.
    public let secretValue: String

    /// Unchecked on purpose: the only public way in is `BrokerTokenRules.parse(_:)`, which
    /// applies the shape rules. `internal` so the tests can cover the store paths.
    init(unchecked value: String) {
        self.secretValue = value
    }

    public var description: String { "BrokerToken(redacted)" }
    public var debugDescription: String { "BrokerToken(redacted)" }
}

/// Why a candidate string is not an acceptable token. Every case is content-free: it names a
/// shape violation, never the value itself.
public enum BrokerTokenValidation: String, Error, Equatable, Sendable {
    case empty
    case tooShort
    case tooLong
    case containsWhitespace
    case containsNonASCII
    case containsControlCharacter
}

/// Why the token path could not produce a credential. Also content-free.
public enum BrokerTokenError: Error, Equatable, Sendable {
    /// No token has been provisioned on this install.
    case absent
    /// A stored or entered value failed `BrokerTokenRules`.
    case invalid(BrokerTokenValidation)
    /// The keystore refused (OSStatus only — never the value, never a payload).
    case storeUnavailable(Int32)
}

/// Shape rules for the static bearer token.
///
/// Deliberately strict and boring: a token is 24–512 printable ASCII characters with **no
/// interior whitespace**. 24 characters of a base62 alphabet is ≈143 bits, which is above the
/// 128-bit floor a static shared secret should have; the upper bound is the practical header
/// size. Surrounding whitespace/newlines are trimmed (a pasted value commonly carries them),
/// nothing else is normalised — a value that needs repairing is rejected, not guessed at.
public enum BrokerTokenRules {

    public static let minimumLength = 24
    public static let maximumLength = 512
    public static let authorizationScheme = "Bearer"

    public static func parse(_ raw: String) -> Result<BrokerToken, BrokerTokenValidation> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }

        for scalar in trimmed.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                return .failure(.containsControlCharacter)
            }
            if scalar.value > 0x7E {
                return .failure(.containsNonASCII)
            }
            if CharacterSet.whitespaces.contains(scalar) {
                return .failure(.containsWhitespace)
            }
        }

        let length = trimmed.count
        guard length >= minimumLength else { return .failure(.tooShort) }
        guard length <= maximumLength else { return .failure(.tooLong) }
        return .success(BrokerToken(unchecked: trimmed))
    }

    /// The only place the value is turned into something that leaves the process — and it only
    /// goes into a request header.
    public static func authorizationValue(for token: BrokerToken) -> String {
        "\(authorizationScheme) \(token.secretValue)"
    }
}

/// Where the token lives at runtime. The app's implementation is a device-only Keychain item
/// (`Sources/HidApp/BrokerTokenKeychain.swift`); tests use in-memory doubles.
public protocol BrokerTokenStore: Sendable {
    /// `nil` when nothing has been provisioned yet. Throws `BrokerTokenError` when the store
    /// itself is unusable or holds a value that does not pass `BrokerTokenRules`.
    func read() throws -> BrokerToken?
    func write(_ token: BrokerToken) throws
    func clear() throws
}

/// Resolves the credential for one request.
///
/// Fail closed by construction: `token()` has exactly one success path — a provisioned token.
/// There is no "anonymous" mode, no default value and no fallback origin, so a missing or
/// unusable token ends the cloud attempt instead of sending an unauthenticated request.
public struct StaticBrokerTokenProvider: Sendable {
    private let store: any BrokerTokenStore

    public init(store: any BrokerTokenStore) {
        self.store = store
    }

    public func token() throws -> BrokerToken {
        guard let token = try store.read() else { throw BrokerTokenError.absent }
        return token
    }

    /// True when a usable token is provisioned. Never exposes the value.
    public func isProvisioned() -> Bool {
        let stored: BrokerToken? = try? store.read()
        return stored != nil
    }
}

// MARK: - broker origin (owner-entered, never shipped)

/// Why a candidate origin is not acceptable. Content-free.
public enum BrokerOriginValidation: String, Error, Equatable, Sendable {
    case empty
    case notHTTPS
    case malformed
    /// The shipped placeholder (`*.invalid`) is not a deployment.
    case placeholder
    /// `https://user:pass@host` — credentials must never ride in the URL.
    case hasUserInfo
    case hasQueryOrFragment
    /// A bare origin only: `scheme://host[:port]`, no path beyond `/`.
    case hasPath
}

/// Shape rules for the broker origin the owner enters on the device.
///
/// The shipped `Info.plist` value ends in `.invalid` on purpose, so an unconfigured build
/// cannot reach anything. This type is the only way a real origin enters the app: HTTPS only
/// (no cleartext downgrade, ADR §8), no embedded credentials, no path, query or fragment.
public enum BrokerOriginRules {

    public static func parse(_ raw: String) -> Result<URL, BrokerOriginValidation> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        guard var components = URLComponents(string: trimmed) else { return .failure(.malformed) }
        guard components.user == nil, components.password == nil else {
            return .failure(.hasUserInfo)
        }
        guard components.scheme?.lowercased() == "https" else { return .failure(.notHTTPS) }
        guard let host = components.host, !host.isEmpty else { return .failure(.malformed) }
        guard !host.lowercased().hasSuffix(".invalid") else { return .failure(.placeholder) }
        guard components.query == nil, components.fragment == nil else {
            return .failure(.hasQueryOrFragment)
        }
        let path = components.path
        guard path.isEmpty || path == "/" else { return .failure(.hasPath) }

        components.scheme = "https"
        components.path = ""
        guard let url = components.url else { return .failure(.malformed) }
        return .success(url)
    }
}

/// Where the owner-entered origin lives at runtime. Since v1.2 it is **the same atomic Keychain
/// item** as the token (`hu.hid.broker` / `default`, delta §2.3): the app's implementation reads
/// the origin out of that item, and the protocol exists only so `BrokerSession` can be tested
/// without a Keychain. There is no `UserDefaults` copy, and the token never travels alone.
public protocol BrokerOriginStore: Sendable {
    func read() -> URL?
    /// Kept for the protocol's shape; the app's implementation refuses a token-less write.
    func write(_ url: URL)
    func clear()
}
