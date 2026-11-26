import Foundation

/// Every input the machine accepts. UI events and provider callbacks share one enum so a
/// late provider callback is ordered against user actions by construction.
public enum Action: Sendable, Equatable {
    // user intent — conversation
    case tapTalk(Speaker)
    case stopTapped
    case retryTranslation(TurnID)
    case cancelTranslation(TurnID)
    case playTapped(TurnID)
    case pauseTapped
    case clearConfirmed
    case setAutoplay(Bool)
    case setUILanguage(UILanguage)
    case rationaleDismissed

    // user intent — cloud consent (delta §3, §8.2 T52–T59)
    /// The sheet was presented (a talk tap at `CN0`, `Review`, or Privacy `Turn on`).
    case consentSheetOpened
    /// `Both of us agree — turn on`.
    case grantConsent
    /// `Not now`, the scrim, the grabber drag or the escape gesture — all four are identical.
    case declineConsent
    /// `Turn off` confirmed on the system alert (Privacy).
    case revokeConsent
    /// The sheet closed without a decision (scene left, or a dismissal the UI already mapped).
    case consentSheetClosed

    // user intent — setup (delta §2)
    case brokerConfigChanged(BrokerConfigState)
    /// An authenticated exchange succeeded: the only producer of `C2` (§6.3).
    case authenticatedExchangeSucceeded
    /// A credential code arrived on a real request: the only producer of `C3` (§6.2).
    case credentialRejected
    case brokerReachabilityChanged(BrokerReachability)
    /// `B05b`'s `Try again` resolved the transport (no application bytes, no bearer).
    case transportAttemptSucceeded
    case transportAttemptFailed

    // permission / environment
    case micPermissionChanged(MicPermission)
    case reachabilityChanged(NetworkStatus)
    case pairAvailabilityChanged(PairAvailability)
    case packsChanged(PackStatus)
    case localCapabilityChanged(LocalCapability)
    case localVoiceChanged(LocalVoice)

    // scene lifecycle
    case backgrounded
    case interrupted(TurnIncompleteReason)
    /// `AVAudioSession` reported a route change. The machine decides from `AudioRoutePolicy`
    /// whether it ends the capturing turn; the app's own session setup posts one of these on
    /// every turn start and it must be inert.
    case audioRouteChanged(AudioRouteReason)
    case foregrounded

    // capture
    case partial(String)
    /// Voiced 20 ms frames the capture layer **released for upload** in the active turn.
    /// Client-owned truth for a partial-free ASR stage (`SPEECH-V1-LOCAL-DELTA` §2): a count,
    /// never placeholder text.
    case captureVoiced(frames: Int)
    case vadEnded
    case tick(Date)

    // transport losses (delta §5.2 `B06a` / `B06b`)
    /// The socket dropped while the turn was still capturing (`S2`).
    case transportLostWhileListening
    /// The socket dropped after `Stop`; `dispatched` decides which sent-state line the card carries.
    case transportLostWhileTranslating(dispatched: Bool)

    // provider results (all fenced by TurnID)
    case asrFinal(turnID: TurnID, text: String)
    case translationSucceeded(turnID: TurnID, text: String)
    case translationFailed(turnID: TurnID, failure: TranslationFailure)
    case audioPrepared(turnID: TurnID)
    case audioUnavailable(turnID: TurnID)
    /// No installed voice matches the target locale exactly (`F2`, not `F1`): the translation
    /// stays on screen and the card carries local instructions only.
    case voiceUnavailable(turnID: TurnID)
    /// The broker answered `asr.no_speech` / `pcm.empty`: nothing was said, so the card becomes
    /// `F7` (`Not translated · Nothing heard`) by *server* verdict, never by a local guess.
    case nothingHeard(turnID: TurnID)
    case playbackFinished(turnID: TurnID)
    case toastExpired
}

/// Side effects the machine asks the world to perform. Nothing here touches UIKit: the
/// app layer (and the tests) decide how each effect is executed.
public enum Effect: Sendable, Equatable {
    case presentRationale
    case presentConsentSheet
    case requestSystemMicPermission
    case openCapture(turnID: TurnID, direction: Direction)
    case closeCapture
    case sendStart(turnID: TurnID, direction: Direction)
    case sendEnd(turnID: TurnID, reason: EndReason)
    case sendCancel(turnID: TurnID, reason: CancelReason)
    /// Translate exactly once per committed source text (D3, ADR §4 rule 3/4).
    case requestTranslation(turnID: TurnID, text: String, direction: Direction)
    case cancelTranslation(turnID: TurnID)
    /// Local (on-device) synthesis of the final translated text.
    case prepareSpeech(turnID: TurnID, text: String, locale: String)
    case startPlayback(turnID: TurnID, locale: String)
    case stopPlayback
    case announce(String)
    case toast(Toast)
    /// Make the ordinary preferences durable (`DurableSettings`). The app layer owns the write; the
    /// reducer only decides *when* — a durable preference is never written by a view.
    case persistSettings
    /// A provisional decision was taken because the UX spec has no answer (see `SpecGaps`).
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

/// UI thresholds — base §4.9 names these as `UserDefaults`-style keys with these defaults.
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
    /// base §6.4: the **local** audio engine may prepare for at most 2 s before falling to F2.
    /// There is one audio source in the local pipeline, so there is one number.
    public var audioPrepareTimeoutMS: Int = 2_000
    /// Client adapter §2: no speech for 5 s → back to Ready, nothing sent.
    public var noSpeechTimeoutMS: Int = 5_000
    /// `B05b` `Try again`: one TCP + TLS attempt, cancelled on `.ready`, 5 s (§2.6).
    public var transportAttemptTimeoutMS: Int = 5_000
    /// `E1b`'s transient confirmation (§1.5 rule 4).
    public var micReadyDwellMS: Int = 4_000

    public init() {}
}

/// Timings and spec-gap policy the machine runs with.
///
/// Deliberately *not* called `Environment`: `HidCore` is imported by the SwiftUI target,
/// where `Environment` is the property-wrapper type (and `\.colorScheme` key path type).
/// A same-named public type in scope makes every `@Environment(...)` in AppModel ambiguous.
public struct HidRuntimeEnvironment: Sendable {
    public var timings: Timings
    public var policy: SpecGapPolicy

    public init(timings: Timings = Timings(), policy: SpecGapPolicy = .v1_2Closure) {
        self.timings = timings
        self.policy = policy
    }
}
