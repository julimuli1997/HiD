import Foundation

/// Every input the machine accepts. UI events and provider callbacks share one enum so a
/// late provider callback is ordered against user actions by construction.
public enum Action: Sendable, Equatable {
    // user intent
    case tapTalk(Speaker)
    case stopTapped
    case retryTranslation(TurnID)
    case cancelTranslation(TurnID)
    case playTapped(TurnID)
    case pauseTapped
    case clearConfirmed
    case setAutoplay(Bool)
    case setUILanguage(UILanguage)
    case setConsent(ConsentState)
    case rationaleDismissed

    // permission / environment
    case micPermissionChanged(MicPermission)
    case reachabilityChanged(NetworkStatus)
    case pairAvailabilityChanged(PairAvailability)
    case packsChanged(PackStatus)

    // scene lifecycle
    case backgrounded
    case interrupted(TurnIncompleteReason)
    case foregrounded

    // capture
    case partial(String)
    case captureVoiced(frames: Int)
    case vadEnded
    case tick(Date)

    // provider results (all fenced by TurnID)
    case asrFinal(turnID: TurnID, text: String)
    case translationSucceeded(turnID: TurnID, text: String)
    case translationFailed(turnID: TurnID, failure: TranslationFailure)
    case audioPrepared(turnID: TurnID)
    case audioUnavailable(turnID: TurnID)
    case voiceUnavailable(turnID: TurnID)
    case playbackFinished(turnID: TurnID)
    case toastExpired
}

/// Side effects the machine asks the world to perform. Nothing here touches UIKit: the
/// app layer (and the tests) decide how each effect is executed.
public enum Effect: Sendable, Equatable {
    case presentRationale
    case requestSystemMicPermission
    case openCapture(turnID: TurnID, direction: Direction)
    case closeCapture
    case sendStart(turnID: TurnID, direction: Direction)
    case sendEnd(turnID: TurnID, reason: EndReason)
    case sendCancel(turnID: TurnID, reason: CancelReason)
    /// Translate exactly once per committed source text (D3, ADR §4 rule 3/4).
    case requestTranslation(turnID: TurnID, text: String, direction: Direction)
    case cancelTranslation(turnID: TurnID)
    case prepareSpeech(turnID: TurnID, text: String, locale: String)
    case startPlayback(turnID: TurnID, locale: String)
    case stopPlayback
    case announce(String)
    case toast(Toast)
    /// A provisional decision was taken because the UX spec has no answer (B1–B6).
    case specGap(SpecGapID)
    case diagnostic(DiagnosticEvent)
}

/// `end` frame reason (speech-v1 `$defs/clientEnd`).
public enum EndReason: String, Sendable, Equatable {
    case stop, vad
}

/// `cancel` frame reason (speech-v1 `$defs/clientCancel`).
public enum CancelReason: String, Sendable, Equatable {
    case user, direction_change, background, route_change, overflow
}

/// UI thresholds — spec §4.9 names these as `UserDefaults`-style keys with these defaults.
/// They are *UI* constants, not architecture performance promises.
public struct Timings: Sendable, Equatable {
    public var silenceHintMS: Int = 3_000
    public var slowTranslationMS: Int = 4_000
    public var cancelAvailableMS: Int = 12_000
    public var minTurnMS: Int = 300
    public var maxTurnMS: Int = 60_000
    public var partialThrottleMS: Int = 150
    public var toastDwellMS: Int = 4_000
    public var replayCooldownMS: Int = 250
    /// ADR §4 rule 7 / client adapter §2: new capture no earlier than 250 ms after output.
    public var playbackGuardMS: Int = 250
    /// §6.4: audio engine may prepare for at most 2 s before falling to F2.
    public var audioPrepareTimeoutMS: Int = 2_000
    /// Client adapter §2: no speech for 5 s → back to Ready, nothing sent.
    public var noSpeechTimeoutMS: Int = 5_000

    public init() {}
}

/// Timings and spec-gap policy the machine runs with.
///
/// Deliberately *not* called `Environment`: `HidCore` is imported by the SwiftUI target,
/// where `Environment` is the property-wrapper type (and `\.colorScheme` key path type).
/// A same-named public type in scope makes every `@Environment(...)` in `HidApp`
/// ambiguous (`'Environment' is ambiguous for type lookup in this context`).
public struct HidRuntimeEnvironment: Sendable {
    public var timings: Timings
    public var policy: SpecGapPolicy

    public init(timings: Timings = Timings(), policy: SpecGapPolicy = .pendingDesignV1_1) {
        self.timings = timings
        self.policy = policy
    }
}
