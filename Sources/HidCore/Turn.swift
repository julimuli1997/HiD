import Foundation

/// Identity of one turn. A fresh UUID per turn; it is the fence for every provider
/// callback (ADR §4 rule 6, `[B]` TV-10).
public struct TurnID: Hashable, Sendable, Codable, CustomStringConvertible {
    public let raw: UUID
    public init(raw: UUID = UUID()) { self.raw = raw }
    public var description: String { raw.uuidString.lowercased() }
}

/// Turn phases from spec §4 (`S` = success path, `F` = end). `F4` (discarded) has no
/// phase because the card does not exist; `F5` is screen-level, not a turn state.
public enum TurnPhase: Sendable, Equatable, Hashable {
    case listening          // S2 (+ §4.6 silence hint carried as a flag)
    case finalSource        // S3
    case translating        // S4
    case slowTranslating    // S4b
    case done               // S5
    case failed             // F1
    case audioUnavailable   // F2
    case incomplete         // F3
    case rejected           // F6

    /// True while the turn still owns the microphone. Only `S2` may capture.
    public var isCapturing: Bool { self == .listening }

    /// True while a translation request may still be outstanding.
    public var isTranslating: Bool { self == .translating || self == .slowTranslating }
}

/// The three service-authored reasons the UI is allowed to print (spec §4.5), plus the
/// two non-service outcomes that are *not* service failures.
public enum TranslationFailure: Sendable, Equatable, Hashable {
    case noConnection           // `error.noConnection`
    case serviceUnavailable     // `error.serviceUnavailable`
    case timeout                // `error.timeout`
    /// T16: the user tapped Cancel. Never rendered as "Translation failed" (spec gap B1).
    case cancelledByUser
    /// F6: the pair is accepted but this utterance was rejected.
    case couldNotProcess        // `error.couldNotProcess`
}

/// Why a turn stopped before it produced a translation (spec §9.1/§9.2).
public enum TurnIncompleteReason: Sendable, Equatable, Hashable {
    case background
    case interruption
}

/// Why a completed turn has no audio (F2).
public enum AudioUnavailableCause: Sendable, Equatable, Hashable {
    /// No installed voice matches the target locale exactly — text only, never a cloud voice.
    case noLocalVoice
    /// Preparing or starting playback failed on the device.
    case engine
}

/// Playback state of a completed turn's target audio (spec §6.4).
public enum AudioState: Sendable, Equatable, Hashable {
    case none        // not requested yet
    case preparing   // dots, max 2 s (§6.4)
    case ready       // play triangle
    case playing     // pause glyph
    case unavailable // slashed speaker (F2)
}

/// One utterance by one speaker — the only content the app holds, always in RAM
/// (spec §2.1 D7, ADR §8).
public struct Turn: Sendable, Equatable, Identifiable {
    public let id: TurnID
    public let direction: Direction
    /// Capture start. Ordering is by this value, never by completion (spec §3, §4.8).
    public let startedAt: Date

    /// Provisional while listening, frozen after Stop (D3).
    public private(set) var sourceText: String
    public private(set) var targetText: String?
    public private(set) var phase: TurnPhase
    public private(set) var audio: AudioState
    /// §4.6: "Listening… speak now" is showing (no words yet, 3 s elapsed).
    public private(set) var silenceHintVisible: Bool
    /// §4.4 T13: the slow-translation `Cancel` action is revealed.
    public private(set) var cancelAffordanceVisible: Bool
    /// §4.5 reason line / §4.2 `Stopped at 1:00` note.
    public private(set) var footer: CopyKey?
    public private(set) var failure: TranslationFailure?
    /// Set when Stop happened at/near the 60 s ceiling (§4.2, T8).
    public private(set) var stoppedAtCeiling: Bool
    /// The final source text that was actually submitted to translation (idempotency
    /// guard: retry re-sends this text, never audio — §8.6).
    public private(set) var submittedSourceText: String?
    /// When the translation request started (drives the 4 s / 12 s thresholds, §4.4).
    public private(set) var translationStartedAt: Date?
    /// Voiced 20 ms frames the capture layer released for upload in this turn (client truth).
    public private(set) var capturedVoicedFrames: Int
    /// Why this turn has no audio, when it has none.
    public private(set) var audioUnavailableCause: AudioUnavailableCause?

    public init(id: TurnID = TurnID(), direction: Direction, startedAt: Date) {
        self.id = id
        self.direction = direction
        self.startedAt = startedAt
        self.sourceText = ""
        self.targetText = nil
        self.phase = .listening
        self.audio = .none
        self.silenceHintVisible = false
        self.cancelAffordanceVisible = false
        self.footer = nil
        self.failure = nil
        self.stoppedAtCeiling = false
        self.submittedSourceText = nil
        self.capturedVoicedFrames = 0
        self.audioUnavailableCause = nil
    }

    /// §4.2/§4.3: text is provisional while listening, final afterwards. The *only*
    /// signal that words are fixed is this flag (rendered as 20 pt → 17 pt + no caret).
    public var isProvisional: Bool { phase == .listening }

    /// True when the server has produced any source text (a partial or a final).
    public var hasSourceText: Bool {
        !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the turn has content at all: text from the server **or** voiced audio the
    /// client's own VAD gate released for upload.
    ///
    /// The second clause is what makes a *partial-free* ASR stage work (SPEECH-V1-LOCAL-DELTA
    /// §2). Local full-turn ASR answers only after `end` and never emits `asr.partial`, so with
    /// text-only truth a 4 s utterance looked empty: the 3 s hint fired over live speech, Stop
    /// took the B6 "nothing heard" path, and the broker's real `asr.final` was then dropped as
    /// stale. `capturedVoicedFrames` is client-owned truth — a frame count, never invented text
    /// — and the ≥3-frame / 60 ms threshold belongs to `VADGate` (`openVotes`), which decides
    /// whether a frame is released for upload at all.
    public var hasContent: Bool { hasSourceText || capturedVoicedFrames > 0 }

    public var accessibilityLanguage: String { direction.sourceLocale }
    public var targetAccessibilityLanguage: String { direction.targetLocale }

    // MARK: mutations used by the machine only

    mutating func applyPartial(_ text: String) {
        sourceText = text
        silenceHintVisible = false
    }

    mutating func freezeSource(_ finalText: String?) {
        if let finalText, !finalText.isEmpty { sourceText = finalText }
    }

    mutating func setPhase(_ newPhase: TurnPhase) { phase = newPhase }
    mutating func setAudio(_ newAudio: AudioState) { audio = newAudio }
    mutating func setFooter(_ key: CopyKey?) { footer = key }
    mutating func setFailure(_ failure: TranslationFailure?) { self.failure = failure }
    mutating func setTargetText(_ text: String?) { targetText = text }
    mutating func setSilenceHint(_ visible: Bool) { silenceHintVisible = visible }
    mutating func setCancelAffordance(_ visible: Bool) { cancelAffordanceVisible = visible }
    mutating func setStoppedAtCeiling(_ value: Bool) { stoppedAtCeiling = value }
    mutating func markSubmitted(text: String) { submittedSourceText = text }
    mutating func setTranslationStartedAt(_ date: Date?) { translationStartedAt = date }
    mutating func recordVoicedFrames(_ count: Int) { capturedVoicedFrames += max(0, count) }
    mutating func setAudioUnavailableCause(_ cause: AudioUnavailableCause?) { audioUnavailableCause = cause }
}
