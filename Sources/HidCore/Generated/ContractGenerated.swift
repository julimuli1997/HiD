// GENERATED FILE — do not edit.
//
// Produced by tools/generate_contracts.py from the broker's own contract files:
//   contracts/speech-v1.errors.json  sha256 4d54028a9082e9b39d76a8859bcfe7e4ab751195e9088c84124c9fa618f184d3
//   contracts/speech-v1.events.json  sha256 2283a46080fe6958ccff7be05f8bcb8d71d7dbfb6a65fd413f38ef80c5dda8e1
//
// `ContractConformanceTests` re-reads those JSON files and fails if this file drifts in
// either direction (a code added here, a code added upstream, or a changed attribute).

import Foundation

/// Every stable error code the broker can emit (closed registry, contract v1.0.0).
public enum ErrorCode: String, Sendable, CaseIterable, Codable, Hashable {
    case authUnauthorized = "auth.unauthorized"
    case authTokenInvalid = "auth.token_invalid"
    case authTokenExpired = "auth.token_expired"
    case authScopeDenied = "auth.scope_denied"
    case authChallengeInvalid = "auth.challenge_invalid"
    case authChallengeExpired = "auth.challenge_expired"
    case authAttestInvalid = "auth.attest_invalid"
    case authAttestCounterReplay = "auth.attest_counter_replay"
    case authAttestUnavailable = "auth.attest_unavailable"
    case authStoreUnavailable = "auth.store_unavailable"
    case cloudDisabled = "cloud.disabled"
    case cloudNotConfigured = "cloud.not_configured"
    case pcmBadFrame = "pcm.bad_frame"
    case pcmOverflow = "pcm.overflow"
    case pcmEmpty = "pcm.empty"
    case wsBadJson = "ws.bad_json"
    case wsProtocolViolation = "ws.protocol_violation"
    case wsBadSeq = "ws.bad_seq"
    case wsTurnRequired = "ws.turn_required"
    case requestInvalid = "request.invalid"
    case turnInProgress = "turn.in_progress"
    case turnAlreadyFinished = "turn.already_finished"
    case turnNotFound = "turn.not_found"
    case turnCancelled = "turn.cancelled"
    case asrTimeout = "asr.timeout"
    case asrNoSpeech = "asr.no_speech"
    case asrProviderUnavailable = "asr.provider_unavailable"
    case asrUnauthorized = "asr.unauthorized"
    case asrQuotaExceeded = "asr.quota_exceeded"
    case asrBadAudio = "asr.bad_audio"
    case mtTimeout = "mt.timeout"
    case mtProviderUnavailable = "mt.provider_unavailable"
    case mtTransientRetryExhausted = "mt.transient_retry_exhausted"
    case mtUnauthorized = "mt.unauthorized"
    case mtQuotaExceeded = "mt.quota_exceeded"
    case mtUnsupportedPair = "mt.unsupported_pair"
    case mtBadRequest = "mt.bad_request"
    case mtEmptyText = "mt.empty_text"
    case mtTextTooLong = "mt.text_too_long"
    case ttsProviderUnavailable = "tts.provider_unavailable"
    case ttsFirstFrameTimeout = "tts.first_frame_timeout"
    case ttsUnauthorized = "tts.unauthorized"
    case ttsVoiceUnavailable = "tts.voice_unavailable"
    case ttsEmptyText = "tts.empty_text"
    case ttsTextTooLong = "tts.text_too_long"
    case limitRate = "limit.rate"
    case limitConcurrency = "limit.concurrency"
    case internalError = "internal.error"
}

/// One registry row: stage, transport mapping and retryability.
public struct ErrorRegistryEntry: Sendable, Equatable {
    public let stage: String
    public let http: Int?
    public let wsClose: Int?
    public let retryable: Bool
    public let message: String
}

public enum ErrorRegistry {
    public static let byCode: [ErrorCode: ErrorRegistryEntry] = [
        .authUnauthorized: ErrorRegistryEntry(stage: "auth", http: 401, wsClose: 4401, retryable: false, message: "Missing, malformed or unverifiable credentials."),
        .authTokenInvalid: ErrorRegistryEntry(stage: "auth", http: 401, wsClose: 4401, retryable: false, message: "Scoped token is not valid for this broker."),
        .authTokenExpired: ErrorRegistryEntry(stage: "auth", http: 401, wsClose: 4401, retryable: true, message: "Scoped token expired (10 minute TTL); attest a fresh assertion."),
        .authScopeDenied: ErrorRegistryEntry(stage: "auth", http: 403, wsClose: 4403, retryable: false, message: "Token does not carry the scope required for this endpoint."),
        .authChallengeInvalid: ErrorRegistryEntry(stage: "auth", http: 409, wsClose: nil, retryable: true, message: "Challenge unknown or already consumed by another attempt."),
        .authChallengeExpired: ErrorRegistryEntry(stage: "auth", http: 410, wsClose: nil, retryable: true, message: "Challenge exceeded its 5 minute validity; request a new one."),
        .authAttestInvalid: ErrorRegistryEntry(stage: "auth", http: 401, wsClose: 4401, retryable: false, message: "App Attest assertion failed verification."),
        .authAttestCounterReplay: ErrorRegistryEntry(stage: "auth", http: 401, wsClose: 4401, retryable: false, message: "Assertion counter did not advance; possible replay."),
        .authAttestUnavailable: ErrorRegistryEntry(stage: "auth", http: 503, wsClose: 4402, retryable: true, message: "App Attest verification is not provisioned on this deployment (gate, not a bypass)."),
        .authStoreUnavailable: ErrorRegistryEntry(stage: "auth", http: 503, wsClose: 4402, retryable: true, message: "Auth registry store is unreachable."),
        .cloudDisabled: ErrorRegistryEntry(stage: "provider", http: 503, wsClose: 4402, retryable: false, message: "Cloud speech is not enabled for this deployment; uploads are refused."),
        .cloudNotConfigured: ErrorRegistryEntry(stage: "provider", http: 503, wsClose: 4402, retryable: false, message: "Cloud speech is enabled but provider credentials are missing (provisioning gate)."),
        .pcmBadFrame: ErrorRegistryEntry(stage: "pcm", http: nil, wsClose: nil, retryable: false, message: "Binary audio frame is not exactly 640 bytes of 16 kHz mono PCM16 LE."),
        .pcmOverflow: ErrorRegistryEntry(stage: "pcm", http: nil, wsClose: nil, retryable: false, message: "Turn exceeded the 640000 byte (20 s) PCM cap; upload stopped."),
        .pcmEmpty: ErrorRegistryEntry(stage: "pcm", http: nil, wsClose: nil, retryable: false, message: "Turn ended without any accepted audio."),
        .wsBadJson: ErrorRegistryEntry(stage: "protocol", http: nil, wsClose: 4400, retryable: false, message: "Text frame is not valid JSON for speech-v1."),
        .wsProtocolViolation: ErrorRegistryEntry(stage: "protocol", http: nil, wsClose: 4400, retryable: false, message: "Control message does not match speech-v1."),
        .wsBadSeq: ErrorRegistryEntry(stage: "protocol", http: nil, wsClose: nil, retryable: false, message: "Client seq is not strictly increasing for this turn."),
        .wsTurnRequired: ErrorRegistryEntry(stage: "protocol", http: nil, wsClose: nil, retryable: false, message: "Audio or end/cancel arrived without an open turn."),
        .requestInvalid: ErrorRegistryEntry(stage: "protocol", http: 422, wsClose: nil, retryable: false, message: "Request body or query does not match speech-v1 (field names only are reported)."),
        .turnInProgress: ErrorRegistryEntry(stage: "turn", http: nil, wsClose: nil, retryable: true, message: "A turn is already active on this connection; cancel it first."),
        .turnAlreadyFinished: ErrorRegistryEntry(stage: "turn", http: nil, wsClose: nil, retryable: false, message: "Turn already produced its terminal result; duplicate end ignored."),
        .turnNotFound: ErrorRegistryEntry(stage: "turn", http: nil, wsClose: nil, retryable: false, message: "No turn with this turnId is open."),
        .turnCancelled: ErrorRegistryEntry(stage: "turn", http: nil, wsClose: nil, retryable: true, message: "Turn cancelled; no final transcript or translation will be emitted for it."),
        .asrTimeout: ErrorRegistryEntry(stage: "asr", http: nil, wsClose: nil, retryable: true, message: "No ASR final within the end-of-turn deadline (1.5 s cloud/fixture, 3 s local)."),
        .asrNoSpeech: ErrorRegistryEntry(stage: "asr", http: nil, wsClose: nil, retryable: false, message: "No recognisable speech in the turn; nothing is translated."),
        .asrProviderUnavailable: ErrorRegistryEntry(stage: "asr", http: 503, wsClose: nil, retryable: true, message: "Speech provider unreachable."),
        .asrUnauthorized: ErrorRegistryEntry(stage: "asr", http: 502, wsClose: nil, retryable: false, message: "Speech provider rejected the broker credentials."),
        .asrQuotaExceeded: ErrorRegistryEntry(stage: "asr", http: 429, wsClose: nil, retryable: true, message: "Speech provider throttled the broker."),
        .asrBadAudio: ErrorRegistryEntry(stage: "asr", http: 422, wsClose: nil, retryable: false, message: "Speech provider rejected the audio stream."),
        .mtTimeout: ErrorRegistryEntry(stage: "mt", http: 504, wsClose: nil, retryable: true, message: "Translation did not complete within the 1 s deadline."),
        .mtProviderUnavailable: ErrorRegistryEntry(stage: "mt", http: 503, wsClose: nil, retryable: true, message: "Translator unreachable."),
        .mtTransientRetryExhausted: ErrorRegistryEntry(stage: "mt", http: 503, wsClose: nil, retryable: true, message: "One transient retry (200 ms backoff) already spent inside the deadline."),
        .mtUnauthorized: ErrorRegistryEntry(stage: "mt", http: 502, wsClose: nil, retryable: false, message: "Translator rejected the broker credentials."),
        .mtQuotaExceeded: ErrorRegistryEntry(stage: "mt", http: 429, wsClose: nil, retryable: true, message: "Translator throttled the broker."),
        .mtUnsupportedPair: ErrorRegistryEntry(stage: "mt", http: 400, wsClose: nil, retryable: false, message: "Only hu-HU to de-DE and de-DE to hu-HU are supported."),
        .mtBadRequest: ErrorRegistryEntry(stage: "mt", http: 400, wsClose: nil, retryable: false, message: "Translation request is malformed."),
        .mtEmptyText: ErrorRegistryEntry(stage: "mt", http: 422, wsClose: nil, retryable: false, message: "Empty source text is never translated."),
        .mtTextTooLong: ErrorRegistryEntry(stage: "mt", http: 413, wsClose: nil, retryable: false, message: "Source text exceeds the 2000 character request cap."),
        .ttsProviderUnavailable: ErrorRegistryEntry(stage: "tts", http: 503, wsClose: nil, retryable: true, message: "TTS provider unreachable."),
        .ttsFirstFrameTimeout: ErrorRegistryEntry(stage: "tts", http: 504, wsClose: nil, retryable: true, message: "No audio within the 900 ms first-frame deadline."),
        .ttsUnauthorized: ErrorRegistryEntry(stage: "tts", http: 502, wsClose: nil, retryable: false, message: "TTS provider rejected the broker credentials."),
        .ttsVoiceUnavailable: ErrorRegistryEntry(stage: "tts", http: 422, wsClose: nil, retryable: false, message: "Requested voice is not available in this deployment."),
        .ttsEmptyText: ErrorRegistryEntry(stage: "tts", http: 422, wsClose: nil, retryable: false, message: "Empty text is never synthesised."),
        .ttsTextTooLong: ErrorRegistryEntry(stage: "tts", http: 413, wsClose: nil, retryable: false, message: "Text exceeds the 1000 character synthesis cap."),
        .limitRate: ErrorRegistryEntry(stage: "limit", http: 429, wsClose: 4429, retryable: true, message: "Rate limit exceeded; back off (Retry-After)."),
        .limitConcurrency: ErrorRegistryEntry(stage: "limit", http: 429, wsClose: 4429, retryable: true, message: "Concurrency ceiling reached; one active turn per token."),
        .internalError: ErrorRegistryEntry(stage: "internal", http: 500, wsClose: 1011, retryable: true, message: "Unexpected broker failure; no payload is logged."),
    ]

    public static func entry(for code: ErrorCode) -> ErrorRegistryEntry {
        // Every case is present by construction (drift test).
        byCode[code]!
    }

    public static var closeCodes: Set<Int> {
        Set(byCode.values.compactMap(\.wsClose))
    }
}

/// Transport limits published as data by the wire contract.
public enum WireLimits {
    public static let activeTurns = 1
    public static let frameBytes = 640
    public static let sampleRateHz = 16000
    public static let channels = 1
    public static let pcmCapBytes = 640000
    public static let pcmCapSeconds = 20
    public static let asrFinalDeadlineMs = 1500
    public static let asrFinalDeadlineMsLocal = 3000
    public static let startDeadlineMs = 2000
    public static let mtDeadlineMs = 1000
    public static let mtTransientRetryBackoffMs = 200
    public static let ttsFirstFrameDeadlineMs = 900
    public static let clientNoSpeechTimeoutMs = 5000
    public static let clientTransportQueueMs = 400
}

/// Server event `type` values (from the wire schema).
public enum WireEventType: String, Sendable, CaseIterable, Codable {
    case asrFinal = "asr.final"
    case asrPartial = "asr.partial"
    case error = "error"
    case mtFinal = "mt.final"
    case ready = "ready"
}

/// Wire `direction` enum.
public enum WireDirection: String, Sendable, CaseIterable, Codable {
    case huDe = "hu-de"
    case deHu = "de-hu"
}

/// `end` frame reasons.
public enum WireEndReason: String, Sendable, CaseIterable, Codable {
    case stop = "stop"
    case vad = "vad"
}

/// `cancel` frame reasons.
public enum WireCancelReason: String, Sendable, CaseIterable, Codable {
    case user = "user"
    case directionChange = "direction_change"
    case background = "background"
    case routeChange = "route_change"
    case overflow = "overflow"
}
