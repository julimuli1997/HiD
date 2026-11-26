import Foundation

/// The `config` axis — **one** axis, never collapsed with the credential's fate or with the
/// broker's reachability (delta §1.1, invariant 2).
///
/// `C5` (a transient Keychain write failure) is deliberately *not* a case: it is a save outcome,
/// never persisted configuration. A failed write leaves the previous item byte-identical and the
/// axis unchanged (§2.3, `T41`).
public enum BrokerConfigState: Sendable, Equatable, Hashable {
    /// `C0` — no item: nothing entered yet, or the owner cleared it.
    case notSetUp
    /// `C1` — an item exists and **no authenticated response has been observed**. A save always
    /// lands here, including a replacement: verification is never inherited (§2.4, `T38`, `T43`).
    case saved
    /// `C2` — the broker accepted at least one authenticated request at this device time.
    case verified(at: Date)
    /// `C3` — a **credential** code arrived on a real request (§6.2). Only a credential code may
    /// set this; a 5xx, a timeout, a TLS failure or a `cloud.*` code never does.
    case rejected

    /// `config ∈ {C1, C2}` — the egress precondition (§1.4).
    public var isSetUp: Bool {
        switch self {
        case .saved, .verified: true
        case .notSetUp, .rejected: false
        }
    }

    /// The pill on the `Private broker` row. `C3` keeps `Set up`: the word that carries the state
    /// is the subline, never a hue (§2.5).
    public var showsSetUpPill: Bool {
        switch self {
        case .saved, .verified, .rejected: true
        case .notSetUp: false
        }
    }

    public var code: String {
        switch self {
        case .notSetUp: "C0"
        case .saved: "C1"
        case .verified: "C2"
        case .rejected: "C3"
        }
    }
}

/// What the broker's side looks like from this device. Learned in exactly two ways — a transport
/// result or an authenticated response — and **never** a credential state (§1.1 invariant 3).
public enum BrokerReachability: Sendable, Equatable, Hashable {
    case unknown
    /// The transport answered and nothing is known to be wrong.
    case reachable
    /// DNS / TLS / connect timeout / ingress 5xx: the broker did not answer → `B05b`.
    case unreachable
    /// An authenticated response carried `cloud.disabled` / `cloud.not_configured` → `B05c`.
    case serviceNotEnabled
    /// An authenticated response carried `asr|mt|tts.unauthorized` → `B05c`.
    case providerAuthFailed

    /// Which detail line the Settings row shows on its second line, if any (§2.5).
    public var settingsDetail: CopyKey? {
        switch self {
        case .unknown, .reachable: nil
        case .unreachable: nil  // the subline itself becomes `Not reachable.`
        case .serviceNotEnabled: .settingsServiceBrokerDetailCloudDisabled
        case .providerAuthFailed: .settingsServiceBrokerDetailProviderAuth
        }
    }
}

/// Local on-device translation capability (`local.mt`). `unverified` behaves exactly like
/// `unbuilt` — fail closed (§7.4).
public enum LocalCapability: String, Sendable, Equatable, Hashable, CaseIterable {
    case unbuilt, unverified, verified

    /// `L01` is true from launch and has no transition.
    public var isL01: Bool { self != .verified }
}

/// Exact-locale voice availability for the target language (`local.voice`). `de-AT` is `missing`
/// for `de-DE`: only an exact match counts (§7.1).
public enum LocalVoice: String, Sendable, Equatable, Hashable, CaseIterable {
    case unchecked, exact, missing
}

/// The one atomic credential item: **origin and token together** (§2.3).
///
/// The type exists to make "one item, one write, one swap" a property of the model rather than of a
/// view: there is no way to represent a stored origin without a token or the reverse.
public struct BrokerCredential: Sendable, Equatable,
                                CustomStringConvertible, CustomDebugStringConvertible {
    /// `https` origin, `scheme://host[:port][/path]`, no query, no fragment, no user-info.
    public let origin: URL
    /// The raw bearer value. Redacted in `description`; only `authorizationValue` reads it.
    public let token: BrokerToken

    public init(origin: URL, token: BrokerToken) {
        self.origin = origin
        self.token = token
    }

    /// Declared, but inert until the type also conformed: `String(describing:)` used reflection and
    /// printed the origin. `BrokerRestartTests.testTheStoredTokenIsNeverPrintable` caught it.
    public var description: String { "BrokerCredential(redacted)" }
    public var debugDescription: String { "BrokerCredential(redacted)" }
}

/// Where the single item lives. The app's implementation is the device-only Keychain
/// (`Sources/HidApp/KeychainBrokerSetup.swift`); tests use an in-memory double.
public protocol BrokerSetupStore: Sendable {
    /// `nil` when nothing is stored. Throws `BrokerSetupStoreError` when the store is unusable.
    func read() throws -> BrokerCredential?
    /// One atomic write. A throw must leave the previous item byte-identical (`C5`).
    func write(_ credential: BrokerCredential) throws
    func clear() throws
}

/// Store failures are content-free: an OSStatus, never a value, never a payload.
public enum BrokerSetupStoreError: Error, Equatable, Sendable {
    case unavailable(Int32)
    case corrupt
}

/// Why an address cannot be saved. The message is a deck row; the value is never echoed (§2.2).
public enum BrokerAddressError: String, Error, Equatable, Sendable {
    case empty
    case notHTTPS
    case malformed
    case placeholder
    case hasUserInfo
    case hasQueryOrFragment
}

/// Address rules for `C-ENTRY` (§2.2): trim, complete a bare host to `https://<host>` **before**
/// the save attempt, then accept `https` + non-empty host + optional port + optional path prefix,
/// and reject user-info, query and fragment.
///
/// Deliberately different from the staging rules in one way and one way only: a **path prefix** is
/// accepted here because a tailnet Serve origin may be served under one. The fail-closed
/// placeholder still cannot be stored.
public enum BrokerAddressRules {

    public static func normalise(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("://") { return trimmed }
        return "https://" + trimmed
    }

    public static func parse(_ raw: String) -> Result<URL, BrokerAddressError> {
        let candidate = normalise(raw)
        guard !candidate.isEmpty else { return .failure(.empty) }
        guard var components = URLComponents(string: candidate) else { return .failure(.malformed) }
        guard components.user == nil, components.password == nil else { return .failure(.hasUserInfo) }
        guard components.scheme?.lowercased() == "https" else { return .failure(.notHTTPS) }
        guard let host = components.host, !host.isEmpty else { return .failure(.malformed) }
        guard !host.lowercased().hasSuffix(".invalid") else { return .failure(.placeholder) }
        guard components.query == nil, components.fragment == nil else {
            return .failure(.hasQueryOrFragment)
        }
        components.scheme = "https"
        // A trailing slash is the empty path, not a prefix.
        if components.path == "/" { components.path = "" }
        guard let url = components.url else { return .failure(.malformed) }
        return .success(url)
    }

    public static var errorCopyKey: CopyKey { .brokerSetupErrorAddress }
}

/// What a save attempt produced. `storageFailed` carries no OSStatus into the UI — the copy is the
/// approved sentence and the code only reaches the content-free diagnostics channel.
public enum BrokerSaveOutcome: Sendable, Equatable {
    case saved
    case rejectedAddress(BrokerAddressError)
    case rejectedToken(BrokerTokenValidation)
    case storageFailed
}

/// What a read of the one item found. The distinction is the point: `absent` is a fact about this
/// install (nothing was ever entered, or it was cleared), `unreadable` is a fact about this moment
/// (protected data, a locked device, a corrupt payload). Collapsing the second into the first
/// rewrites a good configuration to `C0` with an empty address on screen.
public enum BrokerSetupReadState: Sendable, Equatable {
    case absent
    case present
    case unreadable(BrokerSetupStoreError)
}

/// The one save path: normalise → validate address → resolve token (entered, or the stored one when
/// the field is empty) → **one** atomic write. No probe, no socket, no success claim (§2.4).
public struct BrokerSetupService: Sendable {
    private let store: any BrokerSetupStore

    public init(store: any BrokerSetupStore) {
        self.store = store
    }

    /// Absent / present / unreadable — see `BrokerSetupReadState`. Never throws, never reports a
    /// failure as an empty install.
    public func readState() -> BrokerSetupReadState {
        do {
            return try store.read() == nil ? .absent : .present
        } catch let error as BrokerSetupStoreError {
            return .unreadable(error)
        } catch {
            // A store that throws something other than its own error contract has produced an
            // unusable answer: treat it as corruption, never as "nothing stored".
            return .unreadable(.corrupt)
        }
    }

    public func storedCredential() -> BrokerCredential? {
        (try? store.read()) ?? nil
    }

    /// True when an item **is known to exist** — the only thing the UI may know about the secret
    /// (§2.7). A failed read is not knowledge, so it is `false` here and visible as
    /// `readState() == .unreadable(_)`.
    public func hasStoredItem() -> Bool {
        readState() == .present
    }

    /// The stored origin, for the `Address` field. Not a secret: it is shown again on re-entry.
    public func storedOrigin() -> URL? {
        storedCredential()?.origin
    }

    /// The stored token, for the runtime request path only.
    public func storedToken() -> BrokerToken? {
        storedCredential()?.token
    }

    public func save(address: String, tokenField: String) -> BrokerSaveOutcome {
        let origin: URL
        switch BrokerAddressRules.parse(address) {
        case .success(let url): origin = url
        case .failure(let error): return .rejectedAddress(error)
        }

        let stored = storedCredential()
        let typed = tokenField.trimmingCharacters(in: .whitespacesAndNewlines)

        let token: BrokerToken
        if typed.isEmpty {
            // An empty field keeps the stored token (§2.3); with nothing stored it is an error.
            guard let existing = stored?.token else { return .rejectedToken(.empty) }
            token = existing
        } else {
            switch BrokerTokenRules.parse(typed) {
            case .success(let parsed): token = parsed
            case .failure(let validation): return .rejectedToken(validation)
            }
        }

        do {
            try store.write(BrokerCredential(origin: origin, token: token))
            return .saved
        } catch {
            return .storageFailed
        }
    }

    /// `Clear` deletes the item. No server-side revocation is claimed anywhere (§2.4, `T44`).
    public func clear() -> Bool {
        do {
            try store.clear()
            return true
        } catch {
            return false
        }
    }
}

/// The mapping from a broker code to the UI it may produce (§6.2). Only the two credential-code
/// families below may touch `config`; everything else is turn-local or provider-level.
public enum BrokerOutcome: Sendable, Equatable {
    case credentialRejected
    case serviceNotEnabled
    case providerAuthFailed
    /// DNS / TLS / connect timeout / ingress 5xx: the broker did not answer (`B05b`).
    case transportUnreachable
    case turnLocal(TranslationFailure)
    case voiceUnavailable
    case nothingHeard
    case pairUnavailable

    public static func forCode(_ code: ErrorCode) -> BrokerOutcome? {
        switch code {
        // --- credentials: the only codes that may set C3 / B02 ---------------------
        case .authUnauthorized, .authTokenInvalid, .authTokenExpired, .authScopeDenied:
            return .credentialRejected
        // --- the broker answered, but cannot serve cloud translation --------------
        case .cloudDisabled, .cloudNotConfigured:
            return .serviceNotEnabled
        case .asrUnauthorized, .mtUnauthorized, .ttsUnauthorized:
            return .providerAuthFailed
        // --- turn-local: no persistent banner (§6.2) ------------------------------
        case .asrTimeout:
            return .turnLocal(.asrTimeout)
        case .mtTimeout:
            return .turnLocal(.timeout)
        case .asrProviderUnavailable, .mtProviderUnavailable, .ttsProviderUnavailable,
             .mtTransientRetryExhausted, .limitRate, .limitConcurrency,
             .asrQuotaExceeded, .mtQuotaExceeded, .internalError,
             .wsBadJson, .wsProtocolViolation, .wsBadSeq, .wsTurnRequired,
             .turnInProgress, .turnAlreadyFinished, .turnNotFound, .turnCancelled:
            return .turnLocal(.serviceUnavailable)
        case .asrBadAudio, .pcmBadFrame, .pcmOverflow,
             .mtBadRequest, .mtEmptyText, .mtTextTooLong,
             .ttsEmptyText, .ttsTextTooLong, .requestInvalid:
            return .turnLocal(.couldNotProcess)
        // `pcm.empty`: the broker accepted no audio at all. With a client-side VAD gate that is
        // the expected shape of a silent turn, not a protocol violation — same outcome as
        // `asr.no_speech` (`F7`), which is the code the local recogniser normally produces.
        case .asrNoSpeech, .pcmEmpty:
            return .nothingHeard
        case .ttsVoiceUnavailable, .ttsFirstFrameTimeout:
            return .voiceUnavailable
        case .mtUnsupportedPair:
            return .pairUnavailable
        // The minting family is closed on this broker (ADR-002 §"minting endpoints"), and this
        // client never calls it. A code from it is a server-side change, so it must not be read as
        // a credential verdict on the owner's saved token: fail the turn, keep `C` unchanged.
        case .authAttestInvalid, .authAttestCounterReplay, .authChallengeInvalid,
             .authChallengeExpired, .authAttestUnavailable, .authStoreUnavailable:
            return .turnLocal(.serviceUnavailable)
        }
    }
}
