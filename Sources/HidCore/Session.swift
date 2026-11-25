import Foundation

/// iOS record permission, re-read on `sceneDidBecomeActive` (spec §7.4).
public enum MicPermission: String, Sendable, Equatable, Hashable {
    case undetermined, granted, denied, restricted
}

public enum NetworkStatus: String, Sendable, Equatable, Hashable {
    case online, offline
}

/// Pair-level availability **signal** from the service or the pack status — never
/// inferred from a failed recognition (spec §8.7).
public enum PairAvailability: String, Sendable, Equatable, Hashable {
    case available, unavailable
}

/// Local translation packs. `offlinePairAvailable = packs == .installed` — the spec's
/// one capability flag for the typed fallback (§8.2).
public enum PackStatus: String, Sendable, Equatable, Hashable {
    case installed, notInstalled
}

/// ADR §8: microphone permission is *not* consent to upload. Two separate consents.
public enum ConsentState: String, Sendable, Equatable, Hashable {
    case undetermined, granted, declined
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

/// One banner at a time (spec §6.6). Precedence across simultaneous conditions is spec
/// gap B2 — see `SpecGaps`.
public enum Banner: String, Sendable, Equatable, Hashable {
    case micDenied
    case micRestricted
    case offlineNoPacks
    case offlineTyped
    case pairUnavailable
    case micReady
}

public enum Toast: String, Sendable, Equatable, Hashable {
    case conversationCleared
    case staleResultDiscarded
    case micTurnedOn
}

public enum DockDisabledReason: String, Sendable, Equatable, Hashable {
    case micDenied
    case micRestricted
    case offline
    case pairUnavailable
}

/// Where translation happens for the current configuration.
public enum TranslationRoute: String, Sendable, Equatable, Hashable {
    /// Cloud speech turn: the broker streams `asr.final` and `mt.final` itself (ADR §5).
    case brokerStream
    /// Typed text, Retry and Local mode: the client issues the translation request, and
    /// the committed text — never the audio — is the payload (§6, §8.6).
    case client
}

/// What the dock renders (spec §6.3).
public enum DockState: Sendable, Equatable, Hashable {
    case idle
    case capturing(TurnID)
    case playing(TurnID)
    case disabled(DockDisabledReason)
}

/// Everything the Conversation screen needs. One value, one reducer, no hidden state —
/// so every transition is reproducible in a test without a UI.
public struct AppState: Sendable, Equatable {
    public var turns: [Turn] = []
    public var activeTurnID: TurnID?
    public var mic: MicPermission = .undetermined
    public var network: NetworkStatus = .online
    public var pair: PairAvailability = .available
    public var packs: PackStatus = .notInstalled
    public var consent: ConsentState = .undetermined
    public var uiLanguage: UILanguage = .english
    /// D5 / §10: optional and **off by default**.
    public var autoplay: Bool = false
    public var playback: PlaybackState = .idle
    public var toast: Toast?
    public var toastDeadline: Date?
    /// Speaker whose talk tap is waiting for the rationale sheet / system prompt (§7.1–§7.2).
    public var pendingSpeaker: Speaker?
    /// Where MT runs: inside the broker's WSS turn (cloud) or as a REST/on-device call.
    /// Typed input, Retry and Local mode use `.client`; the cloud speech turn uses
    /// `.brokerStream` because the broker already emits `mt.final` (§5).
    public var translationRoute: TranslationRoute = .brokerStream
    /// §9.1: no auto-resume, and no new capture within 250 ms of playback ending.
    public var lastPlaybackEndedAt: Date?
    /// §6.4: 250 ms tap cooldown so a double tap cannot start/stop twice.
    public var lastPlaybackTapAt: Date?
    /// When the current `.preparing` audio phase began (2 s cap, §6.4).
    public var audioPrepareStartedAt: Date?
    /// Monotonic-ish wall clock for the machine; driven by `.tick`.
    public var now: Date = .init(timeIntervalSince1970: 0)
    /// Gaps taken during this session (B1–B6). Audit trail only; never rendered.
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

    /// `offlinePairAvailable` (spec §8.2) — one flag, no partial states.
    public var offlinePairAvailable: Bool { packs == .installed }

    /// §8.2: typed entry exists in the primary flow only when offline *and* both packs
    /// are installed. Online it lives behind Settings › Offline, so it is not offered here.
    public var typedEntryAvailable: Bool { network == .offline && offlinePairAvailable }

    /// §2.1 D1/D6: exactly one turn at a time and never during playback.
    public var canStartTurn: Bool {
        activeTurnID == nil && !playback.isActive && talkButtonsEnabled
    }

    /// §6.2/§6.3: disabled when the mic is unavailable, offline without packs, or the
    /// pair is unavailable. Playback removes the buttons entirely (not disabled).
    public var talkButtonsEnabled: Bool {
        if mic == .denied || mic == .restricted { return false }
        if network == .offline && !offlinePairAvailable { return false }
        if pair == .unavailable { return false }
        return true
    }

    /// §6.3 D6: while audio plays the talk buttons are **absent**, not disabled.
    public var talkButtonsVisible: Bool { !playback.isActive && activeTurnID == nil }

    public var dock: DockState {
        if let id = playback.turnID { return .playing(id) }
        if let activeTurnID, activeTurn?.phase.isCapturing == true { return .capturing(activeTurnID) }
        if mic == .denied { return .disabled(.micDenied) }
        if mic == .restricted { return .disabled(.micRestricted) }
        if pair == .unavailable { return .disabled(.pairUnavailable) }
        if network == .offline && !offlinePairAvailable { return .disabled(.offline) }
        return .idle
    }

    /// Number of action-required conditions currently true — used by the B2 gap audit.
    public var simultaneousActionRequiredConditions: Int {
        var count = 0
        if mic == .denied || mic == .restricted { count += 1 }
        if pair == .unavailable { count += 1 }
        if network == .offline && !offlinePairAvailable { count += 1 }
        return count
    }
}
