import Foundation

/// The six decisions the UX handoff (v1.0) does not answer, found by independent QC in
/// `t_9f9d6f43` §4 and handed back to the designer as `t_4f7272c5` (spec v1.1).
///
/// The app **must not invent** product copy or rules. Every place where the machine has
/// to take a provisional decision emits `.specGap(...)`, and `docs/SPEC-GAPS.md` records
/// the exact question, the upstream card and the one-line change that removes the gap.
public enum SpecGapID: String, Sendable, CaseIterable, Hashable, Codable {
    /// B1 — copy for a user-cancelled translation (T16).
    case b1CancelledTranslationCopy
    /// B2 — banner precedence when several action-required states are true.
    case b2BannerPrecedence
    /// B3 — UI-language coverage: §10 promises HU/DE/EN chrome, §17 defines EN only.
    case b3UILanguageChrome
    /// B4 — English chrome for the microphone surfaces is missing from §17.
    case b4MicSurfaceChrome
    /// B5 — disabled-dock caption: §6.3 requires one, §7.3 forbids it for mic denial.
    case b5DisabledDockCaption
    /// B6 — stopping a turn that produced no words after the 3 s silence hint.
    case b6StopWithoutWords
    /// G1 — ADR §8 requires a "Don't send" Local-mode consent; spec §7.1 has only
    /// Continue / Not now. App-lane integration gap, recorded rather than invented.
    case g1LocalModeConsentSurface
    /// G2 — ADR §8 clears the session on background; spec §9.1 keeps the turns and marks
    /// the turn `F3-incomplete`. Both cannot be true, so the retention trigger is recorded
    /// as an open decision instead of being guessed.
    case g2BackgroundRetention

    public var upstreamCard: String {
        switch self {
        case .g1LocalModeConsentSurface, .g2BackgroundRetention:
            "t_360d2bef (ADR §8) ⇄ t_4f7272c5"
        default:
            "t_4f7272c5"
        }
    }
}

/// What Stop does when a turn produced no words after the silence hint (B6).
public enum NoWordsStopPolicy: String, Sendable, Equatable {
    /// Provisional: keep the card with a `Nothing heard` footer.
    case keepCardWithNothingHeard
    /// The alternative the designer may choose.
    case dropSilently
}

/// Which condition wins when several banners are required at once (B2).
public enum BannerCondition: String, Sendable, Equatable, CaseIterable {
    case pairUnavailable
    case micUnavailable
    case networkOfflineWithoutPacks
}

public struct SpecGapPolicy: Sendable, Equatable {
    /// B6 provisional decision.
    public var b6NoWordsStop: NoWordsStopPolicy
    /// B2 provisional precedence (highest first). Replacing, never stacking.
    public var bannerPrecedence: [BannerCondition]
    /// B2 provisional stacking rule: false = replace.
    public var bannersStack: Bool
    /// B5 provisional rule for whether a disabled dock carries a caption line.
    public var disabledDockShowsCaption: Bool

    public init(
        b6NoWordsStop: NoWordsStopPolicy = .keepCardWithNothingHeard,
        bannerPrecedence: [BannerCondition] = [.pairUnavailable, .micUnavailable, .networkOfflineWithoutPacks],
        bannersStack: Bool = false,
        disabledDockShowsCaption: Bool = false
    ) {
        self.b6NoWordsStop = b6NoWordsStop
        self.bannerPrecedence = bannerPrecedence
        self.bannersStack = bannersStack
        self.disabledDockShowsCaption = disabledDockShowsCaption
    }

    /// The only policy this candidate ships with: every open question keeps the
    /// provisional answer and is reported as a gap.
    public static let pendingDesignV1_1 = SpecGapPolicy()
}

extension AppState {
    /// §6.6/§8: at most one banner. Precedence is spec gap B2, so it is data, not a
    /// hard-coded `if` chain — the designer can reorder it in one place.
    public func bannerSelection(_ policy: SpecGapPolicy) -> (banner: Banner?, competing: Bool) {
        var ordered: [(BannerCondition, Banner)] = []
        for condition in policy.bannerPrecedence {
            switch condition {
            case .pairUnavailable:
                if pair == .unavailable { ordered.append((.pairUnavailable, .pairUnavailable)) }
            case .micUnavailable:
                if mic == .denied { ordered.append((.micUnavailable, .micDenied)) }
                if mic == .restricted { ordered.append((.micUnavailable, .micRestricted)) }
            case .networkOfflineWithoutPacks:
                if network == .offline && !offlinePairAvailable {
                    ordered.append((.networkOfflineWithoutPacks, .offlineNoPacks))
                } else if network == .offline && offlinePairAvailable {
                    // §8.2: offline *with* packs upgrades the banner to the typed variant.
                    // That condition is not in the B2 precedence list because it is a
                    // strictly different state (never simultaneous with itself).
                    ordered.append((.networkOfflineWithoutPacks, .offlineTyped))
                }
            }
        }
        let competing = ordered.count > 1
        return (ordered.first?.1, competing)
    }
}
