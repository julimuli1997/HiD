import Foundation

/// The closed set of copy keys used by the machine. Names match spec §17.1/§17.2 where
/// the key exists; keys that the spec does **not** define are declared in `SpecGaps.md`
/// and resolve through `SpecGaps` instead of being silently invented.
public enum CopyKey: String, Sendable, CaseIterable, Hashable {
    // §17.1 dock / cards / status
    case dockSpeakerA = "dock.speakerA"
    case dockSpeakerB = "dock.speakerB"
    case dockStop = "dock.stop"
    case dockListening = "dock.listening"
    case dockPlaying = "dock.playing"
    case dockMicOffDuringPlayback = "dock.micOffDuringPlayback"
    case dockTypeInstead = "dock.typeInstead"
    case cardTranslating = "card.translating"
    case cardStillTranslating = "card.stillTranslating"
    case cardSlowBody = "card.slowBody"
    case cardCancel = "card.cancel"
    case cardRetry = "card.retry"
    case cardRetryAudio = "card.retryAudio"
    case cardAudioUnavailable = "card.audioUnavailable"
    case cardNoVoice = "card.noVoice"
    case cardFailed = "card.failed"
    case cardNotTranslated = "card.notTranslated"
    case cardTurnEndedLeft = "card.turnEndedLeft"
    case cardTurnEndedInterruption = "card.turnEndedInterruption"
    case cardStoppedAtOneMinute = "card.stoppedAtOneMinute"
    case cardListeningPrompt = "card.listeningPrompt"
    // §17.2 reasons
    case errorNoConnection = "error.noConnection"
    case errorServiceUnavailable = "error.serviceUnavailable"
    case errorTimeout = "error.timeout"
    case errorCouldNotProcess = "error.couldNotProcess"
    // §11.4 clear confirmation body (paired, bilingual)
    case clearConfirmationBody = "clear.confirmationBody"

    /// Keys the spec defines. Everything else must come from `SpecGaps`.
    public var isDefinedBySpec: Bool {
        switch self {
        case .cardCancelledByUser, .cardNothingHeard:
            false
        default:
            true
        }
    }

    // MARK: spec-gap keys (B1, B6) — no approved string exists yet.

    /// B1: the footer for a translation the *user* cancelled. §17 has no such string;
    /// §4.5 permits only the three service reasons. Blocked on spec v1.1.
    case cardCancelledByUser = "card.cancelledByUser"
    /// B6: the footer for a turn stopped after the silence hint with no words.
    /// §4.5/§15-T10 define only `< 300 ms → F4`. Blocked on spec v1.1.
    case cardNothingHeard = "card.nothingHeard"
}

/// The reason line printed under a failure. Exactly one of the three service reasons may
/// appear (§4.5); `cancelledByUser` and `couldNotProcess` are separate states.
extension TranslationFailure {
    public var copyKey: CopyKey? {
        switch self {
        case .noConnection: .errorNoConnection
        case .serviceUnavailable: .errorServiceUnavailable
        case .timeout: .errorTimeout
        case .couldNotProcess: .errorCouldNotProcess
        // B1: no approved string. `cardNotTranslated` is the closest *defined* title
        // (§17.1) and is used instead of "Translation failed"; the footer is pending.
        case .cancelledByUser: nil
        }
    }

    /// True when the card must not say "Translation failed" (spec gap B1).
    public var isServiceFailure: Bool {
        switch self {
        case .noConnection, .serviceUnavailable, .timeout, .couldNotProcess: true
        case .cancelledByUser: false
        }
    }

    /// The title key of the card in `F1`.
    public var titleKey: CopyKey {
        isServiceFailure ? .cardFailed : .cardNotTranslated
    }

    /// §6.6 banner / §4.5 footer string for the *defined* cases; `nil` for B1.
    public var footerKey: CopyKey? { copyKey }
}

/// UI language. Affects chrome only, never the spoken/answered language (spec D9).
public enum UILanguage: String, Sendable, Codable, CaseIterable, Hashable {
    case english = "en"
    case hungarian = "hu"
    case german = "de"
}
