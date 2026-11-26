import Foundation

// MARK: - The one banner slot

/// The single banner, in chain order (delta §1.3, §1.5). Rank order *is* chain order: the first
/// condition that blocks a talk tap is also the banner that explains it, so the app can never block
/// on one thing while explaining another.
///
/// There is exactly one banner; a lower rank is never stacked and never hidden — the disabled dock's
/// caption names every true blocker in this same order (§1.6).
public enum ConversationBanner: String, Sendable, Equatable, Hashable, CaseIterable {
    case pairUnavailable      // rank 1, base `F5`
    case micDenied            // rank 2, base `E1-mic-denied`
    case micRestricted        // rank 2, base `E1-mic-restricted`
    case configMissing        // rank 3, `B01`
    case credentialRejected   // rank 4, `B02`
    case consentDeclined      // rank 5, `B04a`
    case consentRevoked       // rank 5, `B04b`
    case offline              // rank 6, `B05a`
    case brokerUnreachable    // rank 7, `B05b`
    case serviceUnavailable   // rank 7, `B05c`
    case micGranted           // rank 8, `E1b`

    public var rank: Int {
        switch self {
        case .pairUnavailable: 1
        case .micDenied, .micRestricted: 2
        case .configMissing: 3
        case .credentialRejected: 4
        case .consentDeclined, .consentRevoked: 5
        case .offline: 6
        case .brokerUnreachable: 7
        case .serviceUnavailable: 7
        case .micGranted: 8
        }
    }

    /// The one state where something is wrong and the dock is **enabled** (`B05c`): the condition
    /// can only be fixed on the broker, so disabling the phone would help nobody (§1.5, §5.2).
    public var disablesDock: Bool {
        switch self {
        case .micGranted, .serviceUnavailable: false
        default: true
        }
    }

    /// The condition is a transport result and may be cleared by a local attempt (`B05b`).
    public var isTransportAttempt: Bool { self == .brokerUnreachable }

    public var titleKey: CopyKey {
        switch self {
        case .pairUnavailable: .bannerPairTitle
        case .micDenied: .bannerMicDeniedTitle
        case .micRestricted: .bannerMicRestrictedTitle
        case .configMissing: .bannerConfigTitle
        case .credentialRejected: .bannerTokenTitle
        case .consentDeclined: .bannerConsentOffTitle
        case .consentRevoked: .bannerConsentRevokedTitle
        case .offline: .bannerOfflineTitle
        case .brokerUnreachable: .bannerUnreachableTitle
        case .serviceUnavailable: .bannerServiceUnavailableTitle
        case .micGranted: .bannerMicReadyTitle
        }
    }

    public var bodyKey: CopyKey? {
        switch self {
        case .pairUnavailable: .bannerPairBody
        case .micDenied: .bannerMicDeniedBody
        case .micRestricted: .bannerMicRestrictedBody
        case .configMissing: .bannerConfigBody
        case .credentialRejected: .bannerTokenBody
        case .consentDeclined: .bannerConsentOffBody
        case .consentRevoked: .bannerConsentRevokedBody
        case .offline: .bannerOfflineBody
        case .brokerUnreachable: .bannerUnreachableBody
        case .serviceUnavailable: .bannerServiceUnavailableBody
        case .micGranted: nil
        }
    }

    /// The paired block, HU then DE, on exactly the surfaces §10.3 permits.
    public var pairedSet: PairedSet? {
        switch self {
        case .pairUnavailable: .pairUnavailable
        case .micDenied: .micDenied
        case .micRestricted: .micRestricted
        case .configMissing, .credentialRejected, .serviceUnavailable: .bannerPaused
        case .consentDeclined: .bannerConsentDeclined
        case .consentRevoked: .bannerConsentRevoked
        case .offline: .offline
        case .brokerUnreachable: .bannerUnreachable
        case .micGranted: nil
        }
    }

    /// Primary action. `B05b` deliberately has **no** `Open Settings`; `B05c` has no `Try again`.
    public var actionKey: CopyKey? {
        switch self {
        case .pairUnavailable: .actionCheckAgain
        // Base §7.3: the restricted variant carries **no action row** — a device policy (Screen
        // Time / MDM) cannot be granted in iOS Settings, so a button there would be a control that
        // cannot help. The same dead end the SET-1 row had for a never-requested permission.
        case .micRestricted: nil
        case .micDenied: .actionOpenSettings
        case .configMissing, .credentialRejected, .serviceUnavailable: .actionOpenAppSettings
        case .consentDeclined, .consentRevoked: .actionReviewConsent
        case .offline, .brokerUnreachable: .actionTryAgain
        case .micGranted: nil
        }
    }

    /// A second, non-destructive action. `Not now` lives only on `E1-mic-denied` of these ranks.
    public var secondaryActionKey: CopyKey? {
        switch self {
        case .micDenied: .actionNotNow
        case .pairUnavailable: .actionSettings
        default: nil
        }
    }

    public var actionHintKey: CopyKey? {
        switch self {
        case .configMissing: .a11yHintOpenAppSettingsConfig
        case .credentialRejected: .a11yHintOpenAppSettingsToken
        case .serviceUnavailable: .a11yHintOpenAppSettingsServiceUnavailable
        case .consentDeclined, .consentRevoked: .a11yHintReviewConsent
        case .offline: .a11yHintTryAgainB05a
        case .brokerUnreachable: .a11yHintTryAgainB05b
        case .pairUnavailable, .micDenied, .micRestricted, .micGranted: nil
        }
    }

    /// The one announcement this banner fires, from the transition that produced it.
    ///
    /// `B04b` is present in the deck but **not** fired: the revocation transition on Privacy owns
    /// that frame's single announcement (`a11y.announce.consentRevoked`), and an arrival is not a
    /// transition (§10 R1a, §9.6).
    public var announcementKey: CopyKey? {
        switch self {
        case .pairUnavailable: nil
        case .micDenied, .micRestricted: nil
        case .configMissing: .a11yAnnounceB01
        case .credentialRejected: .a11yAnnounceB02
        case .consentDeclined: .a11yAnnounceB04a
        case .consentRevoked: nil
        case .offline: .a11yAnnounceB05a
        case .brokerUnreachable: .a11yAnnounceB05b
        case .serviceUnavailable: .a11yAnnounceB05c
        case .micGranted: nil
        }
    }
}

// MARK: - Disabled-dock caption

/// The closed fragment vocabulary, in rank order (§1.6). Each fragment is one deck row; no
/// combination is stored as a string.
public enum DockFragment: String, Sendable, Equatable, Hashable, CaseIterable {
    case pair
    case micOff
    case micRestricted
    case notSetUp
    case tokenRejected
    case consentOff
    case offline
    case brokerUnreachable
    case serviceUnavailable

    public var rank: Int {
        switch self {
        case .pair: 1
        case .micOff, .micRestricted: 2
        case .notSetUp: 3
        case .tokenRejected: 4
        case .consentOff: 5
        case .offline: 6
        case .brokerUnreachable, .serviceUnavailable: 7
        }
    }

    public var copyKey: CopyKey {
        switch self {
        case .pair: .dockCaptionPair
        case .micOff: .dockCaptionMicOff
        case .micRestricted: .dockCaptionMicRestricted
        case .notSetUp: .dockCaptionBrokerMissing
        case .tokenRejected: .dockCaptionTokenRejected
        case .consentOff: .dockCaptionConsentOff
        case .offline: .dockCaptionOffline
        case .brokerUnreachable: .dockCaptionBrokerUnreachable
        case .serviceUnavailable: .dockCaptionServiceUnavailable
        }
    }
}

/// The caption line. `text` is what is drawn (budget-limited, counted overflow); `summary` and
/// `buttonValue` always name **every** true fragment, uncollapsed (§1.6, §10.5).
public struct DockCaption: Sendable, Equatable {
    public let fragments: [DockFragment]
    public let text: String
    public let summary: String
    public let buttonValue: String
    public let overflowCount: Int
    /// How many lines `text` occupies at this size class, measured — the number the budget is
    /// applied to (`CaptionMetrics`). `0` when there is no caption.
    public let lines: Int

    public var isEmpty: Bool { fragments.isEmpty }
}

/// Dynamic Type budgets. The caption never shrinks its type; it grows lines or counts overflow.
public enum CaptionSizeClass: String, Sendable, Equatable, Hashable, CaseIterable {
    case base, ax1Ax2, ax3Ax4, ax5

    /// The budget is in **lines** (§1.6 table), never in fragments.
    public var lineBudget: Int {
        switch self {
        case .base, .ax1Ax2: 2
        case .ax3Ax4: 3
        case .ax5: 4
        }
    }

    /// The size the caption renders at — the same size the metrics are measured at. There is no
    /// smaller size to fall back to (§1.6: "never a smaller type size").
    public var captionPointSize: Double {
        switch self {
        case .base: 11.5
        case .ax1Ax2: 12.5
        case .ax3Ax4: 14.5
        case .ax5: 17
        }
    }
}

// MARK: - Gates

extension AppState {

    /// The one banner for the current frame — recomputed, never stored (§1.5 rule 7).
    public var conversationBanner: ConversationBanner? {
        if pair == .unavailable { return .pairUnavailable }
        if mic == .denied { return .micDenied }
        if mic == .restricted { return .micRestricted }
        switch brokerConfig {
        case .notSetUp: return .configMissing
        case .rejected: return .credentialRejected
        case .saved, .verified: break
        }
        if consent == .declined { return .consentDeclined }
        if consent == .revoked { return .consentRevoked }
        if network != .online { return .offline }
        switch broker {
        case .unreachable: return .brokerUnreachable
        case .serviceNotEnabled, .providerAuthFailed: return .serviceUnavailable
        case .unknown, .reachable: break
        }
        if let until = micReadyUntil, now < until { return .micGranted }
        return nil
    }

    /// §1.4 — no conversation content leaves the device unless all three hold.
    public var egressAllowed: Bool {
        brokerConfig.isSetUp && consent == .granted && network == .online
    }

    /// `Retry` renders enabled only when every gate is open (§5.5). It keeps its 44 pt hit while
    /// disabled, so VoiceOver can still reach it and read why.
    public var retryEnabled: Bool {
        pair == .available
            && brokerConfig.isSetUp
            && consent == .granted
            && network == .online
            && broker == .reachable
    }

    /// The fragments that are true right now, in rank order. The broker fragment renders only while
    /// online — that truth condition is what makes `Offline` and a broker value mutually exclusive
    /// and holds the maximum at five (§1.6).
    public var dockFragments: [DockFragment] {
        var fragments: [DockFragment] = []
        if pair == .unavailable { fragments.append(.pair) }
        if mic == .denied { fragments.append(.micOff) }
        if mic == .restricted { fragments.append(.micRestricted) }
        switch brokerConfig {
        case .notSetUp: fragments.append(.notSetUp)
        case .rejected: fragments.append(.tokenRejected)
        case .saved, .verified: break
        }
        if consent == .declined || consent == .revoked { fragments.append(.consentOff) }
        if network != .online {
            fragments.append(.offline)
        } else {
            switch broker {
            case .unreachable: fragments.append(.brokerUnreachable)
            case .serviceNotEnabled, .providerAuthFailed: fragments.append(.serviceUnavailable)
            case .unknown, .reachable: break
            }
        }
        return fragments.sorted { $0.rank < $1.rank }
    }

    /// The caption for the current frame, at one size class.
    ///
    /// The caption belongs to a **disabled** dock (§1.6). `B05c` is the one state where something is
    /// wrong and the dock is enabled — it renders no caption at all; its explanation is the banner.
    public func dockCaption(sizeClass: CaptionSizeClass = .base) -> DockCaption {
        guard dockDisabled else {
            return DockCaption(fragments: [], text: "", summary: "", buttonValue: "",
                               overflowCount: 0, lines: 0)
        }
        return dockCaption(fragments: dockFragments, sizeClass: sizeClass)
    }

    /// The caption for an explicit fragment list, at one size class and one available width.
    ///
    /// The budget binds by **rendered lines**, not by fragment count (§1.6): `lineBudget` is
    /// 2/2/3/4 lines, so the joined caption is measured at the current type size and every true
    /// fragment renders while it fits ("Nothing is hidden", §1.5 rule 2). Only when the joined list
    /// would exceed the budget does the counted form appear — the highest-ranked fragment exactly
    /// as it renders alone, plus the number of true blockers **not shown**.
    ///
    /// `availableWidth` defaults to the narrowest dock the caption has to survive
    /// (`CaptionMetrics.narrowestDockWidth`), which is the conservative case; a wider container can
    /// only fit more.
    public func dockCaption(fragments: [DockFragment],
                            sizeClass: CaptionSizeClass,
                            availableWidth: Double = CaptionMetrics.narrowestDockWidth) -> DockCaption {
        let ordered = fragments.sorted { $0.rank < $1.rank }
        let texts = ordered.map { CopyDeck.resolve($0.copyKey).text }
        let separator = CopyDeck.resolve(.dockCaptionSeparator).text
        let joined = texts.joined(separator: " \(separator) ")
        let lines = texts.isEmpty
            ? 0
            : CaptionMetrics.lineCount(of: joined, sizeClass: sizeClass, availableWidth: availableWidth)

        let shown: String
        var overflow = 0
        if lines <= sizeClass.lineBudget {
            shown = joined
        } else {
            // Highest-ranked fragment exactly as it renders alone, then the count of the ones
            // **not** shown. Never the total, never a count that includes the visible one.
            overflow = texts.count - 1
            shown = CopyDeck.format(.dockCaptionOverflow, texts[0], overflow)
        }

        let summary = texts.isEmpty
            ? ""
            : CopyDeck.format(.a11yDockSummaryDisabled, texts.joined(separator: ". "))
        let buttonValue = texts.isEmpty
            ? ""
            : CopyDeck.format(.a11yValueUnavailableReason, texts.joined(separator: ", "))

        return DockCaption(
            fragments: ordered,
            text: shown,
            summary: summary,
            buttonValue: buttonValue,
            overflowCount: overflow,
            lines: lines
        )
    }

    /// What the dock renders. `disabled` carries no reason: the caption is the reason, and it names
    /// all of them.
    public var dockMode: DockMode {
        if let id = playback.turnID { return .playing(id) }
        if let activeTurnID, activeTurn?.phase.isCapturing == true { return .capturing(activeTurnID) }
        if let banner = conversationBanner, banner.disablesDock { return .disabled }
        return .idle
    }
}

public enum DockMode: Sendable, Equatable, Hashable {
    case idle
    case capturing(TurnID)
    case playing(TurnID)
    case disabled
}
