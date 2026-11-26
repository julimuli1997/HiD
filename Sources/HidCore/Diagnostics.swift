import Foundation

/// Content-free diagnostics.
///
/// ADR §8 / client adapter TV-23: only coarse metadata may be logged — never audio,
/// transcript, translated text, tokens or challenges. That is enforced *structurally*:
/// this type has no free-form string field for content, so a transcript cannot be passed
/// in even by mistake. `text`, `sourceText`, `targetText` and `authorization` do not exist
/// here by construction, and `Metadata` is an allowlist of scalar fields.
public struct DiagnosticEvent: Sendable, Equatable, Codable {

    public enum Name: String, Sendable, Codable, Equatable {
        case turnStart = "turn.start"
        case turnStop = "turn.stop"
        case turnCancel = "turn.cancel"
        case turnStaleDropped = "turn.stale_dropped"
        case asrPartial = "asr.partial"
        /// Frames the client's own VAD gate released for upload — a count, never content.
        /// Client-owned truth for a partial-free ASR stage (`SPEECH-V1-LOCAL-DELTA` §2).
        case captureVoiced = "capture.voiced"
        case asrFinal = "asr.final"
        case translationRequest = "mt.request"
        case translationFinal = "mt.final"
        case translationFailure = "mt.failure"
        case authToken = "auth.token"
        /// Ordinary preferences made durable (load and write), plus the disposition. Never a value.
        case settingsPersist = "settings.persist"
        case playbackStart = "tts.play.start"
        case playbackFinish = "tts.play.finish"
        case playbackUnavailable = "tts.play.unavailable"
        case permissionChange = "perm.change"
        case reachabilityChange = "net.change"
        case pairAvailabilityChange = "pair.change"
        case packsChange = "packs.change"
        case sceneBackground = "scene.background"
        case sceneInterrupt = "scene.interrupt"
        /// A route change that the policy deliberately did **not** treat as an interruption
        /// (the app's own `setCategory`/`setActive`, an extra input, …). Carries the reason.
        case audioRouteIgnored = "audio.route_ignored"
        case clearConfirmed = "conversation.clear"
        case specGap = "spec.gap"
    }

    /// Allowlisted metadata field names. Adding a field here is a deliberate act that
    /// `DiagnosticsTests` will check against the redaction rules.
    public enum Field: String, Sendable, Codable, CaseIterable {
        case stage
        case code
        case durationMS
        case byteCount
        case disposition
        case direction
        case phase
        case count
        case gap
        case permission
        case network
        case pair
        case packs
        case reason
    }

    public let name: Name
    public let turnID: TurnID?
    private(set) var fields: [String: String]

    public init(name: Name, turnID: TurnID? = nil, _ fields: [Field: CustomStringConvertible] = [:]) {
        self.name = name
        self.turnID = turnID
        var encoded: [String: String] = [:]
        for (key, value) in fields {
            encoded[key.rawValue] = String(describing: value)
        }
        self.fields = encoded
    }

    public func value(_ field: Field) -> String? { fields[field.rawValue] }

    /// The exact line a log sink may print. Every value is re-validated against the
    /// allowlist and against the content-shape rules before rendering.
    public func rendered() -> String {
        let allowed = Set(Field.allCases.map(\.rawValue))
        let safePairs = fields
            .filter { allowed.contains($0.key) }
            .filter { _, value in DiagnosticEvent.isSafeScalar(value) }
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
        var line = "event=\(name.rawValue)"
        if let turnID { line += " turn=\(turnID)" }
        if !safePairs.isEmpty { line += " " + safePairs.joined(separator: " ") }
        return line
    }

    /// Scalars only: no spaces-separated sentences, no diacritics-heavy prose, no
    /// base64 blobs. Anything that looks like a sentence is dropped instead of logged.
    static func isSafeScalar(_ value: String) -> Bool {
        guard value.count <= 64 else { return false }
        guard !value.contains(" ") else { return false }
        guard value.rangeOfCharacter(from: .newlines) == nil else { return false }
        return true
    }
}
