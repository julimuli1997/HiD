import Foundation

/// The questions the *base* design left open, with their current disposition.
///
/// The registry is kept whole on purpose: it is the audit trail from the v1.0 handoff to the
/// approved v1.2 packet. What changed is the **status**: base v1.1.1 closed six of them by name,
/// and the v1.2 delta closed the consent surface. The app emits `.specGap` for **open** gaps only;
/// a closed gap is answered by a clause and a deck row, not by a provisional decision.
public enum SpecGapID: String, Sendable, CaseIterable, Hashable, Codable {
    /// B1 — copy for a user-cancelled translation (base `T16`).
    case b1CancelledTranslationCopy
    /// B2 — banner precedence when several action-required states are true.
    case b2BannerPrecedence
    /// B3 — UI-language coverage: base §10 promised HU/DE/EN chrome, §17 defines EN only.
    case b3UILanguageChrome
    /// B4 — English chrome for the microphone surfaces was missing from §17.
    case b4MicSurfaceChrome
    /// B5 — disabled-dock caption: §6.3 required one, §7.3 forbade it for mic denial.
    case b5DisabledDockCaption
    /// B6 — stopping a turn that produced no words after the silence hint.
    case b6StopWithoutWords
    /// G1 — ADR §8 required a "Don't send" consent for upload; the base sheet had no cloud axis.
    case g1LocalModeConsentSurface
    /// G2 — ADR §8 cleared the session on background; base §9.1 keeps the turns and marks the turn
    /// `F3-incomplete`. Both cannot be true.
    case g2BackgroundRetention

    public var upstreamCard: String {
        switch self {
        case .g1LocalModeConsentSurface, .g2BackgroundRetention:
            "t_360d2bef (ADR §8) ⇄ t_4f7272c5"
        default:
            "t_4f7272c5"
        }
    }

    /// Where the question stands, and what answers it.
    public var disposition: SpecGapDisposition {
        switch self {
        case .b1CancelledTranslationCopy:
            .closed("§17.2 `card.cancelled` + §4.4 `F1-cancelled` (base v1.1.1)")
        case .b2BannerPrecedence:
            .closed("D11 one banner slot, replace-never-stack; extended to eight ranks by delta §1.5")
        case .b3UILanguageChrome:
            .closed("D9 rewritten: chrome is English; everything both speakers need is paired")
        case .b4MicSurfaceChrome:
            .closed("§17.4/§17.5 added every microphone title, body, action and the purpose string")
        case .b5DisabledDockCaption:
            .closed("§6.3.1: one rule for every disabled state — the caption names every blocker")
        case .b6StopWithoutWords:
            .closed("§4.5 `F7-nothing-heard` + `card.nothingHeard` (base v1.1.1)")
        case .g1LocalModeConsentSurface:
            .closed("delta §3: cloud consent is a session axis with its own sheet, separate from the mic grant")
        case .g2BackgroundRetention:
            .open("delta §1.1/§3.7 keep base §9.1; ADR §8's clear-on-background is neither adopted nor re-opened")
        }
    }

    /// True while the app still has to take a documented provisional decision.
    public var isOpen: Bool {
        if case .open = disposition { return true }
        return false
    }
}

public enum SpecGapDisposition: Sendable, Equatable, Hashable {
    case closed(String)
    case open(String)

    public var summary: String {
        switch self {
        case .closed(let clause), .open(let clause): clause
        }
    }
}

/// What Stop does when a turn produced no words after the silence hint (B6).
///
/// Kept as a policy even though the copy is approved: `F7` keeps the card, and the alternative
/// (drop silently) is recorded so the decision stays visible rather than implied.
public enum NoWordsStopPolicy: String, Sendable, Equatable {
    case keepCardWithNothingHeard
    case dropSilently
}

/// The decisions the machine still takes, and nothing else.
public struct SpecGapPolicy: Sendable, Equatable {
    public var b6NoWordsStop: NoWordsStopPolicy

    public init(b6NoWordsStop: NoWordsStopPolicy = .keepCardWithNothingHeard) {
        self.b6NoWordsStop = b6NoWordsStop
    }

    /// The only policy this candidate ships with: every closed gap is answered by its clause, and
    /// the one open gap (G2) keeps the base behaviour and is reported at runtime.
    public static let v1_2Closure = SpecGapPolicy()
}
