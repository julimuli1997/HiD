import Foundation

/// iOS record permission, re-read on `sceneDidBecomeActive` (base §7.4). One axis, never inferred
/// from consent (delta §1.1).
public enum MicPermission: String, Sendable, Equatable, Hashable {
    case undetermined, granted, denied, restricted
}

/// Reachability. `degraded` exists in the model (delta §1.1) and blocks exactly like `offline`:
/// there is no path, so nothing may be buffered for later.
public enum NetworkStatus: String, Sendable, Equatable, Hashable {
    case online, offline, degraded

    public var hasPath: Bool { self == .online }
}

/// Pair-level availability **signal** from the service or the pack status — never
/// inferred from a failed recognition (base §8.7).
public enum PairAvailability: String, Sendable, Equatable, Hashable {
    case available, unavailable
}

/// Local translation packs. Retained because the base deck keeps the rows, but under `L01` the
/// capability is never counted as available unless it was **verified** — unbuilt and unverified
/// are identical and fail closed (delta §7.4).
public enum PackStatus: String, Sendable, Equatable, Hashable {
    case installed, notInstalled
}

/// The cloud **consent** axis: `CN0`…`CN4` (delta §1.1).
///
/// Session authority, not a Setting and not a permission: it survives backgrounding, and it is
/// dropped to `notAsked` by Clear, by a cold start and by a companion change. The OS microphone
/// grant is a different axis and never raises this one (§1.1 invariant 5).
public enum ConsentState: String, Sendable, Equatable, Hashable, CaseIterable {
    /// `CN0`
    case notAsked
    /// `CN1` — the sheet is open. Opening starts nothing: no socket, no probe, no capture.
    case sheetOpen
    /// `CN2`
    case granted
    /// `CN3` — declined explicitly **or** dismissed (scrim, grabber, escape); the two are identical.
    case declined
    /// `CN4` — turned off from Privacy during this conversation.
    case revoked

    public var code: String {
        switch self {
        case .notAsked: "CN0"
        case .sheetOpen: "CN1"
        case .granted: "CN2"
        case .declined: "CN3"
        case .revoked: "CN4"
        }
    }

    /// The Settings pill is **two-state only** (`On`/`Off`); the four states live on Privacy (§3.5).
    public var showsOnPill: Bool { self == .granted }
}

public enum PlaybackState: Sendable, Equatable, Hashable {
    case idle
    case preparing(TurnID)
    case playing(TurnID)

    public var turnID: TurnID? {
        switch self {
        case .idle: nil
        case .preparing(let id), .playing(let id): id
        }
    }

    public var isActive: Bool { self != .idle }
}

public enum Toast: String, Sendable, Equatable, Hashable {
    case conversationCleared
    case staleResultDiscarded
    case micTurnedOn
    case consentTurnedOn
}

/// Where translation happens for the current configuration.
public enum TranslationRoute: String, Sendable, Equatable, Hashable {
    /// Cloud speech turn: the broker streams `asr.final` and `mt.final` itself (ADR §5).
    case brokerStream
    /// `Retry` and the cloud TTS call: the client issues the request, and the committed text —
    /// never the audio — is the payload (delta §5.5, §7.2).
    case client
}

/// Everything the Conversation screen needs. One value, one reducer, no hidden state — so every
/// transition is reproducible in a test without a UI.
///
/// The axes are independent by construction (delta §1.1): `mic`, `config`, `broker`, `consent`,
/// `network`, `pair`, `local.mt` and `local.voice` are stored separately and nothing is derived
/// from a presentation flag.
public struct AppState: Sendable, Equatable {
    public var turns: [Turn] = []
    public var activeTurnID: TurnID?
    public var mic: MicPermission = .undetermined
    public var network: NetworkStatus = .online
    public var pair: PairAvailability = .available
    public var packs: PackStatus = .notInstalled
    public var consent: ConsentState = .notAsked
    public var brokerConfig: BrokerConfigState = .notSetUp
    public var broker: BrokerReachability = .unknown
    public var localCapability: LocalCapability = .unbuilt
    /// `local.voice(target)` for the language the next/current playback would speak. `unchecked`
    /// until the app asks `AVSpeechSynthesisVoice(language:)` for an exact match.
    public var localVoice: LocalVoice = .unchecked
    /// Chrome is English (base §17); the field remains because views read it for nothing but the
    /// paired blocks, which carry their own language.
    public var uiLanguage: UILanguage = .english
    /// D5 / base §10: optional and **off by default**. Autoplay never triggers cloud audio.
    public var autoplay: Bool = false
    public var playback: PlaybackState = .idle
    public var toast: Toast?
    public var toastDeadline: Date?
    /// Speaker whose talk tap is waiting for the rationale sheet / system prompt (base §7.1–§7.2).
    public var pendingSpeaker: Speaker?
    /// Speaker whose talk tap is waiting for the consent sheet (`CN0`, gates 1–4 passed).
    public var pendingConsentSpeaker: Speaker?
    /// `E1b` degrades to the base toast when a rank 1–7 blocker is true; the 4 s deadline is the
    /// same as the toast band's (§1.5 rule 4).
    public var micReadyUntil: Date?
    /// Where MT runs: inside the broker's WSS turn (cloud) or as a client request (`Retry`, typed).
    public var translationRoute: TranslationRoute = .brokerStream
    /// base §9.1: no auto-resume, and no new capture within 250 ms of playback ending.
    public var lastPlaybackEndedAt: Date?
    /// base §6.4: 250 ms tap cooldown so a double tap cannot start/stop twice.
    public var lastPlaybackTapAt: Date?
    /// When the current `.preparing` audio phase began (local 2 s cap, cloud 4 s cap — §10 R2).
    public var audioPrepareStartedAt: Date?
    /// The last authenticated broker exchange succeeded at this device time (`C2`).
    public var lastAuthenticatedAt: Date?
    /// Monotonic-ish wall clock for the machine; driven by `.tick`.
    public var now: Date = .init(timeIntervalSince1970: 0)
    /// Gaps taken during this session. Audit trail only; never rendered.
    public var specGapTrail: [SpecGapID] = []
    /// Turns that were discarded (F4) or cleared — used to fence late results.
    public var retiredTurnIDs: [TurnID] = []

    public init() {}

    // MARK: derived

    public var activeTurn: Turn? {
        guard let activeTurnID else { return nil }
        return turns.first { $0.id == activeTurnID }
    }

    public func turn(_ id: TurnID) -> Turn? {
        turns.first { $0.id == id }
    }

    /// `local.mt` is unbuilt or unverified — `L01`, true from launch, no transition.
    public var localMTUnavailable: Bool { localCapability.isL01 }

    /// `offlinePairAvailable` — one flag, no partial states, and it requires **verified** capability.
    public var offlinePairAvailable: Bool {
        packs == .installed && localCapability == .verified
    }

    /// Under `L01` there is no typed entry anywhere: the dock row, the banner action, the language
    /// sheet and `F6`'s second action are all absent (delta §7.4).
    public var typedEntryAvailable: Bool { false }

    /// base §2.1 D1/D6: exactly one turn at a time and never during playback.
    public var canStartTurn: Bool {
        activeTurnID == nil && !playback.isActive && talkButtonsEnabled
    }

    /// The dock is enabled **iff no rank is true** — the same recompute on every frame, never a
    /// write (§1.5 rule 8). `B05c` is the one rank that leaves it enabled.
    public var talkButtonsEnabled: Bool {
        if mic == .denied || mic == .restricted { return false }
        return !dockDisabled
    }

    public var dockDisabled: Bool {
        guard let banner = conversationBanner else { return false }
        return banner.disablesDock
    }

    /// base §6.3 D6: while audio plays the talk buttons are **absent**, not disabled.
    public var talkButtonsVisible: Bool { !playback.isActive && activeTurnID == nil }

    /// Number of true blockers — used by the diagnostics trail, never rendered.
    public var simultaneousActionRequiredConditions: Int { dockFragments.count }
}
