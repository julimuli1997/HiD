import Foundation

/// Client → broker text frames (`$defs/start|end|cancel`). Built by hand so the exact
/// required fields of the schema are the ones that go on the wire: the broker rejects
/// unknown properties, so a synthesised `Codable` key would be a protocol violation.
public enum ClientControl: Sendable, Equatable {
    case start(turnID: TurnID, seq: Int, direction: Direction)
    case end(turnID: TurnID, seq: Int, reason: EndReason)
    case cancel(turnID: TurnID, seq: Int, reason: CancelReason)

    public var typeName: String {
        switch self {
        case .start: "start"
        case .end: "end"
        case .cancel: "cancel"
        }
    }

    public var turnID: TurnID {
        switch self {
        case .start(let id, _, _):
            return id
        case .end(let id, _, _):
            return id
        case .cancel(let id, _, _):
            return id
        }
    }

    public func jsonObject() -> [String: Any] {
        switch self {
        case .start(let turnID, let seq, let direction):
            [
                "v": 1,
                "type": "start",
                "turnId": turnID.raw.uuidString.lowercased(),
                "seq": seq,
                "direction": direction.wireCode,
                "sampleRate": WireLimits.sampleRateHz,
                "format": "pcm_s16le",
                "channels": WireLimits.channels
            ]
        case .end(let turnID, let seq, let reason):
            [
                "v": 1,
                "type": "end",
                "turnId": turnID.raw.uuidString.lowercased(),
                "seq": seq,
                "reason": reason.rawValue
            ]
        case .cancel(let turnID, let seq, let reason):
            [
                "v": 1,
                "type": "cancel",
                "turnId": turnID.raw.uuidString.lowercased(),
                "seq": seq,
                "reason": reason.rawValue
            ]
        }
    }

    public func jsonData() throws -> Data {
        try JSONSerialization.data(withJSONObject: jsonObject(), options: [])
    }
}

/// Strictly increasing client `seq` across **all** control messages of one connection
/// (client adapter §3). A per-turn counter is a protocol violation.
public struct ClientSequence: Sendable {
    public private(set) var nextSeq: Int

    public init(start: Int = 1) {
        self.nextSeq = max(1, start)
    }

    public mutating func take() -> Int {
        let value = nextSeq
        nextSeq += 1
        return value
    }
}

public enum WireError: Error, Equatable {
    case malformed(String)
    case unknownType(String)
    case unknownCode(String)
    case missingField(String)
    case wrongFieldType(String)
}

/// Broker → client events. Decoding is strict: unknown types, unknown codes, a wrong
/// version and missing required fields all throw rather than producing a half-event.
public enum ServerEvent: Sendable, Equatable {
    case ready(
        turnID: TurnID, seq: Int, direction: Direction,
        sourceLocale: String, targetLocale: String, providerMode: String?
    )
    case partial(turnID: TurnID, seq: Int, text: String, segmentIndex: Int)
    case asrFinal(
        turnID: TurnID, seq: Int, text: String,
        sourceLocale: String, segmentCount: Int, asrLatencyMs: Int?
    )
    case mtFinal(
        turnID: TurnID, seq: Int, text: String,
        engine: String, mtLatencyMs: Int?, mtAttempts: Int?
    )
    case error(code: ErrorCode, stage: String, turnID: TurnID?, seq: Int, message: String, retryable: Bool)

    public var turnID: TurnID? {
        switch self {
        case .ready(let id, _, _, _, _, _): id
        case .partial(let id, _, _, _): id
        case .asrFinal(let id, _, _, _, _, _): id
        case .mtFinal(let id, _, _, _, _, _): id
        case .error(_, _, let id, _, _, _): id
        }
    }

    public var seq: Int {
        switch self {
        case .ready(_, let seq, _, _, _, _): seq
        case .partial(_, let seq, _, _): seq
        case .asrFinal(_, let seq, _, _, _, _): seq
        case .mtFinal(_, let seq, _, _, _, _): seq
        case .error(_, _, _, let seq, _, _): seq
        }
    }

    public var isEventTerminalForTurn: Bool {
        switch self {
        case .mtFinal, .error: true
        default: false
        }
    }

    public static func decode(_ data: Data) throws -> ServerEvent {
        guard !data.isEmpty else { throw WireError.malformed("empty frame") }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw WireError.malformed("not JSON")
        }
        guard let dictionary = object as? [String: Any] else {
            throw WireError.malformed("not a JSON object")
        }
        guard let version = dictionary["v"] as? Int, version == 1 else {
            throw WireError.malformed("unsupported version")
        }
        guard let typeName = dictionary["type"] as? String else {
            throw WireError.missingField("type")
        }

        switch WireEventType(rawValue: typeName) {
        case .ready:
            let turnID = try requireTurnID(dictionary)
            let seq = try requireInt(dictionary, "seq")
            guard let code = dictionary["direction"] as? String,
                  let direction = Direction(wireCode: code)
            else { throw WireError.wrongFieldType("direction") }
            return .ready(
                turnID: turnID,
                seq: seq,
                direction: direction,
                sourceLocale: try requireString(dictionary, "sourceLocale"),
                targetLocale: try requireString(dictionary, "targetLocale"),
                providerMode: dictionary["providerMode"] as? String
            )

        case .asrPartial:
            return .partial(
                turnID: try requireTurnID(dictionary),
                seq: try requireInt(dictionary, "seq"),
                text: try requireString(dictionary, "text"),
                segmentIndex: try requireInt(dictionary, "segmentIndex")
            )

        case .asrFinal:
            return .asrFinal(
                turnID: try requireTurnID(dictionary),
                seq: try requireInt(dictionary, "seq"),
                text: try requireString(dictionary, "text"),
                sourceLocale: try requireString(dictionary, "sourceLocale"),
                segmentCount: try requireInt(dictionary, "segmentCount"),
                asrLatencyMs: dictionary["asrLatencyMs"] as? Int
            )

        case .mtFinal:
            _ = try requireString(dictionary, "sourceLocale")
            _ = try requireString(dictionary, "targetLocale")
            return .mtFinal(
                turnID: try requireTurnID(dictionary),
                seq: try requireInt(dictionary, "seq"),
                text: try requireString(dictionary, "text"),
                engine: try requireString(dictionary, "engine"),
                mtLatencyMs: dictionary["mtLatencyMs"] as? Int,
                mtAttempts: dictionary["mtAttempts"] as? Int
            )

        case .error:
            guard let rawCode = dictionary["code"] as? String else {
                throw WireError.missingField("code")
            }
            guard let code = ErrorCode(rawValue: rawCode) else {
                throw WireError.unknownCode(rawCode)
            }
            let turnID: TurnID?
            if let rawTurn = dictionary["turnId"] as? String {
                guard let parsed = UUID(uuidString: rawTurn) else {
                    throw WireError.wrongFieldType("turnId")
                }
                turnID = TurnID(raw: parsed)
            } else {
                turnID = nil   // schema allows null / absent for connection-scoped errors
            }
            guard let retryable = dictionary["retryable"] as? Bool else {
                throw WireError.missingField("retryable")
            }
            return .error(
                code: code,
                stage: try requireString(dictionary, "stage"),
                turnID: turnID,
                seq: try requireInt(dictionary, "seq"),
                message: try requireString(dictionary, "message"),
                retryable: retryable
            )

        case nil:
            throw WireError.unknownType(typeName)
        }
    }

    private static func requireTurnID(_ dictionary: [String: Any]) throws -> TurnID {
        guard let raw = dictionary["turnId"] as? String else {
            throw WireError.missingField("turnId")
        }
        guard let parsed = UUID(uuidString: raw) else {
            throw WireError.wrongFieldType("turnId")
        }
        return TurnID(raw: parsed)
    }

    private static func requireString(_ dictionary: [String: Any], _ key: String) throws -> String {
        guard let value = dictionary[key] as? String else {
            throw WireError.missingField(key)
        }
        return value
    }

    private static func requireInt(_ dictionary: [String: Any], _ key: String) throws -> Int {
        guard let value = dictionary[key] as? Int else {
            throw WireError.missingField(key)
        }
        return value
    }
}

public enum FenceResult: Sendable, Equatable {
    case deliver
    case duplicateOrOutOfOrder(lastSeq: Int)
    case staleTurn
}

/// Server `seq` must strictly increase per connection and every event must belong to a
/// turn that is still live (ADR §5, client adapter §3). A dropped event does not advance
/// the fence, so a duplicate after a drop is still caught.
public struct EventFence: Sendable {
    public private(set) var lastSeq: Int

    public init(lastSeq: Int = 0) {
        self.lastSeq = lastSeq
    }

    public mutating func accept(
        _ event: ServerEvent,
        activeTurnID: TurnID?,
        liveTurnIDs: Set<TurnID>
    ) -> FenceResult {
        guard event.seq > lastSeq else {
            return .duplicateOrOutOfOrder(lastSeq: lastSeq)
        }
        switch event {
        case .error(_, _, turnID: nil, _, _, _):
            // Connection-scoped error: nothing to fence, but the seq still advances.
            lastSeq = event.seq
            return .deliver
        default:
            guard let turnID = event.turnID, liveTurnIDs.contains(turnID) else {
                return .staleTurn
            }
            lastSeq = event.seq
            return .deliver
        }
    }
}

/// What the client does about a stable error code (ADR §7, client adapter §7). Branches
/// exclusively on the code — never on a message, never on a close reason alone.
public enum ClientRecovery: Sendable, Equatable {
    /// Decode the in-RAM PCM locally; never promote a partial, never re-upload.
    case localDecode
    /// Stop using the cloud for the rest of the session.
    case localModeForSession
    /// Back off for the `Retry-After` delay, then a **new** turn only.
    case backoff(retryAfterSeconds: Int?)
    /// The turn ends with this user-facing reason; the source is kept.
    case failTurn(TranslationFailure)
    /// F6: the pair is fine, this recording was rejected.
    case rejectUtterance
    /// F2: text stays, audio does not.
    case audioUnavailable
    /// Nothing was said: back to Ready, nothing translated.
    case noSpeech
    /// The client sent something wrong: abort the turn, do not retry.
    case clientBug
    /// F5.
    case pairUnavailable
    /// Server fault: Local path.
    case internalFallback
}

public enum RecoveryMap {
    /// Exhaustive by construction: there is no `default`, so adding a code to the registry
    /// is a compile error until its client action is decided.
    public static func recovery(for code: ErrorCode) -> ClientRecovery {
        switch code {
        // --- auth -------------------------------------------------------------
        // Static bearer only (ADR §11, personal-sideload scope): a credential failure is
        // terminal for cloud use in this session. There is no re-attestation, no second
        // credential path and no unauthenticated retry to fall back to, so every auth code
        // degrades exactly like a missing configuration (client adapter §7).
        case .authUnauthorized, .authTokenInvalid, .authTokenExpired,
             .authScopeDenied, .authAttestInvalid, .authAttestCounterReplay,
             .authChallengeInvalid, .authChallengeExpired,
             .authAttestUnavailable, .authStoreUnavailable:
            .localModeForSession

        // --- cloud availability ----------------------------------------------
        case .cloudDisabled, .cloudNotConfigured:
            .localModeForSession

        // --- client protocol bugs: abort the turn, never retry ---------------
        case .pcmBadFrame, .pcmOverflow,
             .wsBadJson, .wsProtocolViolation, .wsBadSeq, .wsTurnRequired,
             .requestInvalid:
            .clientBug
        // `pcm.empty` means the broker accepted **no** audio for the turn. That is not a client
        // bug in the local pipeline: the client's own `VADGate` suppresses silence by design, so a
        // silent turn legitimately uploads nothing and the broker answers `pcm.empty`. Treating it
        // as "nothing was said" is the only mapping that does not turn a silence into a failure —
        // `asr.no_speech` (the more common local answer) maps to the same client outcome.
        case .pcmEmpty, .asrNoSpeech:
            .noSpeech
        case .turnInProgress, .turnAlreadyFinished, .turnNotFound, .turnCancelled:
            .clientBug

        // --- ASR --------------------------------------------------------------
        case .asrTimeout, .asrProviderUnavailable, .asrUnauthorized:
            .localDecode
        case .asrQuotaExceeded:
            .backoff(retryAfterSeconds: nil)
        case .asrBadAudio:
            .rejectUtterance

        // --- MT ---------------------------------------------------------------
        case .mtTimeout:
            .failTurn(.timeout)
        case .mtProviderUnavailable, .mtTransientRetryExhausted:
            .failTurn(.serviceUnavailable)
        case .mtUnauthorized:
            .localModeForSession
        case .mtQuotaExceeded:
            .backoff(retryAfterSeconds: nil)
        case .mtUnsupportedPair:
            .pairUnavailable
        case .mtBadRequest, .mtEmptyText, .mtTextTooLong:
            .rejectUtterance

        // --- TTS --------------------------------------------------------------
        case .ttsProviderUnavailable, .ttsFirstFrameTimeout,
             .ttsUnauthorized, .ttsVoiceUnavailable,
             .ttsEmptyText, .ttsTextTooLong:
            .audioUnavailable

        // --- limits and server faults ----------------------------------------
        case .limitRate, .limitConcurrency:
            .backoff(retryAfterSeconds: nil)
        case .internalError:
            .internalFallback
        }
    }

    /// Convenience for the machine: the recovery that ends a turn with a reason.
    public static func failure(for code: ErrorCode) -> TranslationFailure? {
        if case .failTurn(let failure) = recovery(for: code) { return failure }
        return nil
    }
}
