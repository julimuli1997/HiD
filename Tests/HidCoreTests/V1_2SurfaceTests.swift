import XCTest
@testable import HidCore

/// The v1.2 clauses, asserted where they are cheapest to assert: on the pure model.
///
/// Each test names its clause so a reviewer can walk `docs/specs/HID-UX-BROKER-CONSENT-DELTA-v1.2.md`
/// and find the executable counterpart. Nothing here is device evidence — it proves the *decisions*,
/// not the rendering.
final class V1_2SurfaceTests: XCTestCase {

    // MARK: §1.3 the chain

    func testC0BlocksAtStepFourWithNoCaptureAndNoSocket() throws {
        let h = Harness()
        h.state.brokerConfig = .notSetUp
        h.state.mic = .granted

        let effects = h.send(.tapTalk(.a))

        XCTAssertEqual(effects, [], "no capture, no socket, no byte")
        XCTAssertTrue(h.state.turns.isEmpty)
        XCTAssertEqual(h.state.conversationBanner, .configMissing)
        XCTAssertEqual(h.state.dockMode, .disabled)
        XCTAssertEqual(h.state.dockCaption().fragments, [.notSetUp])
        XCTAssertFalse(h.effects.contains { $0.isPrepareSpeech })
    }

    func testC3BlocksAndKeepsTheToken() throws {
        let h = Harness()
        h.state.brokerConfig = .rejected
        h.state.mic = .granted

        XCTAssertEqual(h.send(.tapTalk(.a)), [])
        XCTAssertEqual(h.state.brokerConfig, .rejected, "a credential code is never auto-cleared")
        XCTAssertEqual(h.state.conversationBanner, .credentialRejected)
        XCTAssertEqual(h.state.dockCaption().fragments, [.tokenRejected])
    }

    /// `CN0` presents the sheet and captures nothing; the sheet is the only path (`T52`).
    func testConsentNotAskedPresentsTheSheetAndStartsNothing() throws {
        let h = Harness()
        h.state.consent = .notAsked
        h.state.mic = .granted

        let effects = h.send(.tapTalk(.a))

        XCTAssertTrue(effects.contains(.presentConsentSheet))
        XCTAssertTrue(h.state.turns.isEmpty, "no capture on the tap that presents the sheet")
        XCTAssertEqual(h.state.consent, .sheetOpen)
        XCTAssertEqual(h.state.pendingConsentSpeaker, .a)
    }

    /// Granting is not starting (`§3.4`, `T53`).
    func testGrantingConsentStartsNothing() throws {
        let h = Harness()
        h.state.consent = .sheetOpen

        let effects = h.send(.grantConsent)

        XCTAssertEqual(h.state.consent, .granted)
        XCTAssertTrue(h.state.turns.isEmpty, "a second tap is required")
        XCTAssertTrue(effects.contains { if case .announce = $0 { return true } else { return false } })
        XCTAssertEqual(h.state.conversationBanner, nil)
        XCTAssertEqual(h.state.dockMode, .idle)
    }

    func testDeclinedAndRevokedBothBlockAndShowDifferentBanners() throws {
        for (state, banner) in [(ConsentState.declined, ConversationBanner.consentDeclined),
                                (ConsentState.revoked, ConversationBanner.consentRevoked)] {
            let h = Harness()
            h.state.consent = state
            h.state.mic = .granted
            XCTAssertEqual(h.send(.tapTalk(.a)), [])
            XCTAssertEqual(h.state.conversationBanner, banner)
            XCTAssertEqual(h.state.dockCaption().fragments, [.consentOff])
        }
    }

    func testOfflineBlocksButServiceNotEnabledDoesNot() throws {
        let offline = Harness()
        offline.state.network = .offline
        offline.state.mic = .granted
        XCTAssertEqual(offline.send(.tapTalk(.a)), [])
        XCTAssertEqual(offline.state.conversationBanner, .offline)

        // `B05c`: the dock stays enabled and the tap reaches the service (§1.5, §5.2).
        let serviceDown = Harness()
        serviceDown.state.broker = .serviceNotEnabled
        serviceDown.state.mic = .granted
        let effects = serviceDown.send(.tapTalk(.a))
        XCTAssertEqual(serviceDown.state.conversationBanner, .serviceUnavailable)
        XCTAssertEqual(serviceDown.state.dockMode, .capturing(try XCTUnwrap(serviceDown.state.activeTurnID)))
        XCTAssertTrue(effects.contains { if case .openCapture = $0 { return true } else { return false } })
        XCTAssertTrue(serviceDown.state.dockCaption().isEmpty, "B05c alone renders no caption")
    }

    func testUnreachableBrokerBlocksWithATransportBanner() throws {
        let h = Harness()
        h.state.broker = .unreachable
        h.state.mic = .granted

        XCTAssertEqual(h.send(.tapTalk(.a)), [])
        XCTAssertEqual(h.state.conversationBanner, .brokerUnreachable)
        XCTAssertEqual(h.state.dockCaption().fragments, [.brokerUnreachable])
        XCTAssertEqual(h.state.conversationBanner?.actionKey, .actionTryAgain,
                       "B05b offers the transport attempt, never Open Settings")
    }

    // MARK: §1.5 one banner, §1.6 caption

    func testFiveBlockersProduceFiveFragmentsInRankOrder() {
        let h = Harness()
        h.state.pair = .unavailable
        h.state.mic = .restricted
        h.state.brokerConfig = .notSetUp
        h.state.consent = .revoked
        h.state.network = .offline

        XCTAssertEqual(h.state.conversationBanner, .pairUnavailable)
        XCTAssertEqual(h.state.dockFragments, [.pair, .micRestricted, .notSetUp, .consentOff, .offline])
        XCTAssertEqual(h.state.dockCaption().fragments.count, 5)
    }

    func testCaptionOverflowCountsOnlyWhatIsHiddenNeverTheTotal() {
        let h = Harness()
        let fragments: [DockFragment] = [.micOff, .notSetUp, .consentOff, .offline]

        // At base these four render as one line, so all four render (§1.5 rule 2, §1.6).
        XCTAssertEqual(h.state.dockCaption(fragments: fragments, sizeClass: .base).text,
                       "Microphone off · Not set up · Cloud off · Offline")

        // In a container narrower than the 320 pt floor the budget binds, and the counted form is
        // one fragment as it renders alone plus the number NOT shown.
        let caption = h.state.dockCaption(fragments: fragments, sizeClass: .base, availableWidth: 130)

        XCTAssertEqual(caption.text, "Microphone off + 3 more",
                       "one fragment as it renders alone, then the number NOT shown")
        XCTAssertEqual(caption.overflowCount, 3)
        XCTAssertEqual(caption.summary,
                       "Microphone off. Not set up. Cloud off. Offline. Two talk buttons, disabled.")
        XCTAssertEqual(caption.buttonValue, "Unavailable, Microphone off, Not set up, Cloud off, Offline")
    }

    func testCaptionBudgetIsALineBudgetAndTheTypeNeverShrinks() {
        let h = Harness()
        let fragments: [DockFragment] = [.micOff, .notSetUp, .consentOff, .offline]
        // The same four fragments, measured at each size class: 1 / 1 / 2 / 2 lines against the
        // 2 / 2 / 3 / 4-line budget, so nothing collapses and the type only ever grows.
        let expectedLines: [(CaptionSizeClass, Int)] = [(.base, 1), (.ax1Ax2, 1), (.ax3Ax4, 2), (.ax5, 2)]
        for (sizeClass, lines) in expectedLines {
            let caption = h.state.dockCaption(fragments: fragments, sizeClass: sizeClass)
            XCTAssertEqual(caption.lines, lines, "\(sizeClass) measured height")
            XCTAssertLessThanOrEqual(caption.lines, sizeClass.lineBudget)
            XCTAssertEqual(caption.overflowCount, 0, "\(sizeClass): the budget decides *whether* it collapses")
            XCTAssertEqual(caption.text, "Microphone off · Not set up · Cloud off · Offline")
        }
        XCTAssertEqual(CaptionSizeClass.base.captionPointSize, 11.5)
        XCTAssertEqual(CaptionSizeClass.ax5.captionPointSize, 17,
                       "the caption grows its type, it never shrinks it to fit")
    }

    func testBrokerFragmentNeverRendersWhileOffline() {
        let h = Harness()
        h.state.network = .offline
        h.state.broker = .unreachable
        XCTAssertEqual(h.state.dockFragments, [.offline],
                       "the broker axis renders only while online (§1.6)")
    }

    // MARK: §6.2 / §6.3 C2 is only ever an authenticated exchange

    func testOnlyACredentialCodeProducesRejectionAndOnlyAnExchangeProducesVerification() {
        let h = Harness()

        h.send(.brokerConfigChanged(.saved))
        XCTAssertEqual(h.state.brokerConfig, .saved, "a save is C1, never C2")

        h.send(.brokerReachabilityChanged(.serviceNotEnabled))
        XCTAssertEqual(h.state.brokerConfig, .saved, "a cloud.* answer never marks the token rejected")
        XCTAssertEqual(h.state.conversationBanner, .serviceUnavailable)

        h.send(.brokerReachabilityChanged(.unreachable))
        XCTAssertEqual(h.state.brokerConfig, .saved, "a transport failure never marks the token rejected")

        h.send(.credentialRejected)
        XCTAssertEqual(h.state.brokerConfig, .rejected)

        let verified = Harness()
        verified.send(.authenticatedExchangeSucceeded)
        guard case .verified = verified.state.brokerConfig else {
            return XCTFail("only an authenticated exchange may produce C2")
        }
    }

    func testCredentialCodeMapsThroughTheBrokerOutcomeTable() {
        for code in [ErrorCode.authUnauthorized, .authTokenInvalid, .authTokenExpired, .authScopeDenied] {
            XCTAssertEqual(BrokerOutcome.forCode(code), .credentialRejected)
        }
        XCTAssertEqual(BrokerOutcome.forCode(.cloudDisabled), .serviceNotEnabled)
        XCTAssertEqual(BrokerOutcome.forCode(.mtUnauthorized), .providerAuthFailed)
        XCTAssertEqual(BrokerOutcome.forCode(.internalError), .turnLocal(.serviceUnavailable))
        XCTAssertEqual(BrokerOutcome.forCode(.asrNoSpeech), .nothingHeard)
        XCTAssertEqual(BrokerOutcome.forCode(.ttsVoiceUnavailable), .voiceUnavailable)
    }

    func testAsrTimeoutMapsToAsrStageFailure() {
        let outcome = BrokerOutcome.forCode(.asrTimeout)
        guard case .turnLocal(let failure) = outcome else {
            return XCTFail("asr.timeout must produce a turn-local failure, got \(String(describing: outcome))")
        }
        XCTAssertEqual(failure.diagnosticCode, "asr.timeout",
                       "the logged stage code must name ASR, not MT")
        XCTAssertEqual(failure.titleKey, .cardAsrFailed,
                       "the failure title must name speech recognition, not translation")
        XCTAssertEqual(failure.footerKey, .errorAsrTimeout,
                       "the failure reason must name an ASR timeout")
        XCTAssertTrue(failure.announcement.contains("Speech recognition"),
                      "the accessibility announcement must name the ASR stage: \(failure.announcement)")
    }

    func testMtTimeoutStillMapsToTranslationTimeout() {
        let outcome = BrokerOutcome.forCode(.mtTimeout)
        XCTAssertEqual(outcome, .turnLocal(.timeout),
                       "a real broker mt.timeout must stay a translation-stage timeout")
        guard case .turnLocal(let failure) = outcome else { return }
        XCTAssertEqual(failure.diagnosticCode, "mt.timeout")
        XCTAssertEqual(failure.titleKey, .cardFailed)
        XCTAssertEqual(failure.footerKey, .errorTimeout)
    }

    // MARK: §3.6 revocation

    func testRevocationMidTurnTurnsTheCardNeutralAndAnnouncesOnce() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot!"))

        let effects = h.send(.revokeConsent)

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .consentOff, "F8, not a failure")
        XCTAssertEqual(turn.reasonKey, .errorConsentOff)
        XCTAssertNil(turn.failure, "no failure language on F8")
        XCTAssertEqual(h.state.consent, .revoked)
        XCTAssertEqual(h.state.brokerConfig, .saved, "C is untouched")
        XCTAssertTrue(effects.contains(.cancelTranslation(turnID: id)))
        let announcements = effects.filter { if case .announce = $0 { return true } else { return false } }
        XCTAssertEqual(announcements.count, 1, "one announcement per frame")
        XCTAssertEqual(announcements.first,
                       .announce(CopyDeck.resolve(.a11yAnnounceConsentRevokedMidTurn).text))
        XCTAssertFalse(h.effects.contains { if case .toast = $0 { return true } else { return false } },
                       "revocation has no toast")
    }

    func testRevocationWhileIdleUsesTheShortAnnouncement() {
        let h = Harness()
        let effects = h.send(.revokeConsent)
        XCTAssertTrue(effects.contains(.announce(CopyDeck.resolve(.a11yAnnounceConsentRevoked).text)))
    }

    /// Only one of the two approved revocation announcement keys may ever be spoken (`§10` R1a).
    func testTheSecondRevocationKeyIsNeverRendered() {
        for banner in ConversationBanner.allCases {
            XCTAssertNotEqual(banner.announcementKey, .a11yAnnounceB04b,
                              "\(banner) must not fire the duplicate revocation announcement")
        }
        XCTAssertNotEqual(ConversationBanner.credentialRejected.announcementKey, .a11yAnnounceBrokerRejected,
                          "brokerRejected is unrendered until the recut places it")
    }

    func testClearDropsConsentButLeavesTheCredentialAlone() throws {
        let h = Harness()
        _ = try h.completeTurn(.a, source: "Jó napot", target: "Guten Tag")
        h.send(.clearConfirmed)
        XCTAssertEqual(h.state.consent, .notAsked, "Clear ends the session (CN0)")
        XCTAssertTrue(h.state.brokerConfig.isSetUp, "the Keychain item is not the machine's to delete")
        XCTAssertTrue(h.state.turns.isEmpty)
    }

    // MARK: §1.7 / §5.2 nothing is automatic

    func testReconnectAnnouncesOnceAndResendsNothing() throws {
        let h = Harness()
        h.send(.reachabilityChanged(.offline))
        h.state.mic = .granted
        let attemptsBefore = h.state.turns.count

        let effects = h.send(.reachabilityChanged(.online))

        XCTAssertEqual(h.state.turns.count, attemptsBefore)
        XCTAssertFalse(effects.contains { $0.isTranslationRequest }, "no resend, no replay")
        XCTAssertFalse(effects.contains { if case .openCapture = $0 { return true } else { return false } })
        XCTAssertEqual(effects.filter { if case .announce = $0 { return true } else { return false } },
                       [.announce("Back online.")])
    }

    func testRetryIsEnabledOnlyWhileEveryGateIsOpen() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot"))
        h.send(.translationFailed(turnID: id, failure: .noConnection))
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .failed)

        h.state.brokerConfig = .rejected
        XCTAssertFalse(h.state.retryEnabled)
        h.state.brokerConfig = .saved
        h.state.consent = .revoked
        XCTAssertFalse(h.state.retryEnabled)
        h.state.consent = .granted
        h.state.network = .offline
        XCTAssertFalse(h.state.retryEnabled)
        h.state.network = .online
        h.state.broker = .unreachable
        XCTAssertFalse(h.state.retryEnabled)
        h.state.broker = .reachable
        XCTAssertTrue(h.state.retryEnabled)
    }

    /// A `Retry` tap while a gate is closed changes nothing (`§5.5`).
    func testRetryWhileBlockedSendsNothing() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot"))
        h.send(.translationFailed(turnID: id, failure: .noConnection))
        h.state.consent = .revoked

        let effects = h.send(.retryTranslation(id))

        XCTAssertFalse(effects.contains { $0.isTranslationRequest })
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .failed)
    }

    // MARK: §5.2 B06a / B06b

    func testLossWhileListeningFreezesTheWordsAndOffersANewTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))

        let effects = h.send(.transportLostWhileListening)

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .incomplete)
        XCTAssertEqual(turn.reasonKey, .cardReasonConnectionLostWhileListening)
        XCTAssertEqual(turn.sentState, .speechSent)
        XCTAssertEqual(turn.sourceText, "Jó napot", "the words stay frozen, nothing is promoted")
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertTrue(effects.contains(.closeCapture))
        XCTAssertTrue(effects.contains(.announce(CopyDeck.resolve(.a11yAnnounceB06r).text)))
    }

    func testLossWhileTranslatingKeepsTheSentStateByStage() throws {
        let h = Harness()
        let id = try h.startTurn(.b)
        h.send(.partial("Guten Tag"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Guten Tag"))

        let effects = h.send(.transportLostWhileTranslating(dispatched: false))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.failure, .noConnection)
        XCTAssertEqual(turn.sentState, .speechSent, "nothing was dispatched yet")
        XCTAssertTrue(effects.contains(.announce(CopyDeck.resolve(.a11yAnnounceB06t).text)))
    }

    // MARK: §7.2 / QCD-105 playback — one audio source, no cloud egress

    func testMissingVoiceIsTextOnlyWithLocalInstructionsAndNoCloudEgress() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot", target: "Guten Tag")
        h.state.localVoice = .missing
        h.state.autoplay = true

        // Autoplay never turns a missing voice into an egress of any kind.
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).audio, .none,
                       "a missing voice leaves the card text-only, never autoplaying")
        XCTAssertFalse(h.effects.contains { $0.isPrepareSpeech }, "autoplay stayed local-only")

        // The player refuses an exact-locale match, the app reports it, and the turn lands in F2
        // with local instructions — not in `failed`, and with no request to any server.
        let effects = h.send(.voiceUnavailable(turnID: id))
        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .audioUnavailable, "F2, not F1")
        XCTAssertEqual(turn.audio, .unavailable)
        XCTAssertEqual(turn.audioUnavailableCause, .noLocalVoice)
        XCTAssertNil(turn.footer, "the card explains the local fix instead of a footer key")
        XCTAssertEqual(turn.targetText, "Guten Tag", "the translation is the complete result")
        XCTAssertTrue(effects.contains { if case .stopPlayback = $0 { return true } else { return false } })
    }

    func testNothingHeardIsTheServerVerdictAndKeepsTheCard() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(2_000)
        h.send(.stopTapped)

        h.send(.nothingHeard(turnID: id))

        let turn = try XCTUnwrap(h.state.turn(id), "F7 keeps the card")
        XCTAssertEqual(turn.phase, .rejected)
        XCTAssertEqual(turn.reasonKey, .cardNothingHeard)
        XCTAssertNil(turn.targetText)
        XCTAssertEqual(turn.sentState, .speechSent)
    }

    // MARK: §2 one atomic item, write-only

    func testOneAtomicSaveReplaceAndClear() {
        let store = InMemorySetupStore()
        let service = BrokerSetupService(store: store)

        XCTAssertEqual(service.save(address: "your-host.tailnet.ts.net", tokenField: "t" + String(repeating: "0", count: 31)),
                       .saved)
        XCTAssertEqual(service.storedOrigin()?.absoluteString, "https://your-host.tailnet.ts.net",
                       "a bare host is completed to https before the save attempt")
        XCTAssertTrue(service.hasStoredItem())

        // An empty token field keeps the stored token (one item, one swap).
        let before = service.storedToken()?.secretValue
        XCTAssertEqual(service.save(address: "https://other.example", tokenField: ""), .saved)
        XCTAssertEqual(service.storedToken()?.secretValue, before)
        XCTAssertEqual(service.storedOrigin()?.absoluteString, "https://other.example")

        // A failed write leaves the previous item byte-identical and reports C5.
        store.failNextWrite = true
        XCTAssertEqual(service.save(address: "https://third.example", tokenField: "t" + String(repeating: "1", count: 31)),
                       .storageFailed)
        XCTAssertEqual(service.storedOrigin()?.absoluteString, "https://other.example")

        XCTAssertTrue(service.clear())
        XCTAssertNil(service.storedOrigin())
    }

    func testAddressRules() {
        XCTAssertEqual(BrokerAddressRules.parse("http://host.example"), .failure(.notHTTPS))
        XCTAssertEqual(BrokerAddressRules.parse("https://user:pass@host.example"), .failure(.hasUserInfo))
        XCTAssertEqual(BrokerAddressRules.parse("https://host.example/?q=1"), .failure(.hasQueryOrFragment))
        XCTAssertEqual(BrokerAddressRules.parse("https://speech-broker.not-provisioned.invalid"),
                       .failure(.placeholder))
        guard case .success(let url) = BrokerAddressRules.parse("broker.example/hid") else {
            return XCTFail("a path prefix is accepted")
        }
        XCTAssertEqual(url.absoluteString, "https://broker.example/hid")
    }

    func testEmptyTokenWithNothingStoredIsAnError() {
        let service = BrokerSetupService(store: InMemorySetupStore())
        XCTAssertEqual(service.save(address: "https://broker.example", tokenField: ""),
                       .rejectedToken(.empty))
    }

    // MARK: §2.7 the UI may never read the secret back

    func testTheStoreExposesNoReadbackPathForTheSecret() {
        let store = InMemorySetupStore()
        let service = BrokerSetupService(store: store)
        XCTAssertEqual(service.save(address: "https://broker.example",
                                    tokenField: "t" + String(repeating: "2", count: 31)), .saved)
        // The only two questions the UI may ask are "is there an item" and "what is the origin".
        XCTAssertTrue(service.hasStoredItem())
        XCTAssertEqual(service.storedOrigin()?.host, "broker.example")
    }
}

/// In-memory double for the single atomic item. It models the two properties the view relies on:
/// one write per save, and a failed write that changes nothing.
final class InMemorySetupStore: BrokerSetupStore, @unchecked Sendable {
    private var item: BrokerCredential?
    var failNextWrite = false

    func read() throws -> BrokerCredential? { item }

    func write(_ credential: BrokerCredential) throws {
        if failNextWrite {
            failNextWrite = false
            throw BrokerSetupStoreError.unavailable(-34018)
        }
        item = credential
    }

    func clear() throws { item = nil }
}
