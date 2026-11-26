import XCTest
@testable import HidCore

/// UI thresholds (spec §4.9), permission flow (§7) and the two gap-governed decisions
/// (B2 banner precedence, B6 stop-without-words). Every assertion is on observable state.
final class TimingAndPermissionTests: XCTestCase {

    // MARK: §4.6 silence hint

    func testSilenceHintAppearsAfterThreeSecondsWithoutWords() throws {
        let h = Harness()
        let id = try h.startTurn(.a)

        h.advance(2_900)
        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).silenceHintVisible)

        h.advance(200)
        XCTAssertTrue(try XCTUnwrap(h.state.turn(id)).silenceHintVisible,
                      "3 s without words is an invitation, not an error")
    }

    func testSilenceHintNeverAppliesToATurnThatAlreadyHasText() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó"))

        h.advance(4_000)

        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).silenceHintVisible)
    }

    // MARK: §4.4 slow translation and Cancel

    func testSlowChipAtFourSecondsAndCancelAtTwelveSeconds() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)

        h.advance(3_900)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .translating)

        h.advance(200)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .slowTranslating,
                       "4 s switches to the no-ETA copy")
        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).cancelAffordanceVisible)

        h.advance(8_000)
        XCTAssertTrue(try XCTUnwrap(h.state.turn(id)).cancelAffordanceVisible,
                      "12 s reveals Cancel")
    }

    // MARK: T8 / §4.2 60 s ceiling

    func testSixtySecondsAutoStopsWithTheOneMinuteNote() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot, egy nagyon hosszú mondat"))

        h.advance(59_000)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .listening)

        h.advance(1_200)

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .translating, "the turn continues into S3")
        XCTAssertTrue(turn.stoppedAtCeiling)
        XCTAssertEqual(turn.footer, .cardStoppedAtOneMinute)
        XCTAssertNil(h.state.activeTurnID, "capture stops at the ceiling")
    }

    // MARK: T10 / B6

    func testShortTapWithNoWordsLeavesNoCard() throws {
        let h = Harness()
        let id = try h.startTurn(.a)

        h.advance(100)
        h.send(.stopTapped)

        XCTAssertNil(h.state.turn(id), "T10: a < 300 ms tap is discarded, no card, no toast")
        XCTAssertTrue(h.state.retiredTurnIDs.contains(id))
    }

    /// T10 / `F4` is the only local discard, and time alone decides it: with a partial-free ASR
    /// stage every legitimate 1–3 s utterance also has no text yet (`QCD-101`).
    func testStopAtOrAboveTheMinimumTurnLengthIsFinalizedNotDiscarded() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(1_900)                     // 1.9 s: no hint yet, still a real turn

        let effects = h.send(.stopTapped)

        let turn = try XCTUnwrap(h.state.turn(id), "a ≥300 ms turn is never discarded")
        XCTAssertEqual(turn.phase, .translating, "Stop finalizes and waits for the broker's final")
        XCTAssertNil(turn.reasonKey)
        XCTAssertFalse(effects.contains { if case .sendCancel = $0 { return true } else { return false } },
                       "the audio was streamed, so it must be ended, not cancelled")
        XCTAssertTrue(effects.contains(.sendEnd(turnID: id, reason: .stop)))
        XCTAssertTrue(effects.gaps.isEmpty, "no spec gap is reported for a plain Stop")
    }

    /// `F7`: the broker says nothing was said. The client keeps the card — unless the documented
    /// `dropSilently` policy is configured, which is the only thing that removes it.
    func testNothingHeardKeepsTheCardByDefault() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(3_500)
        h.send(.stopTapped)

        h.send(.nothingHeard(turnID: id))

        let turn = try XCTUnwrap(h.state.turn(id), "F7 keeps the card")
        XCTAssertEqual(turn.phase, .rejected)
        XCTAssertEqual(turn.reasonKey, .cardNothingHeard)
    }

    func testDropSilentlyPolicyRemovesTheCardOnTheServerVerdict() throws {
        let h = Harness(env: HidRuntimeEnvironment(policy: SpecGapPolicy(b6NoWordsStop: .dropSilently)))
        let id = try h.startTurn(.a)
        h.advance(3_500)
        h.send(.stopTapped)

        h.send(.nothingHeard(turnID: id))

        XCTAssertNil(h.state.turn(id), "the alternative policy drops the card")
        XCTAssertTrue(h.state.retiredTurnIDs.contains(id))
    }

    // MARK: §7 permission flow

    func testFirstTapWithUndeterminedPermissionAsksForTheRationale() throws {
        let h = Harness()
        h.state.mic = .undetermined

        let effects = h.send(.tapTalk(.a))

        XCTAssertEqual(effects, [.presentRationale], "T2: rationale before the system prompt")
        XCTAssertTrue(h.state.turns.isEmpty, "nothing is captured before the user decides")
        XCTAssertEqual(h.state.pendingSpeaker, .a)
    }

    func testGrantingPermissionStartsTheTurnTheUserAskedFor() throws {
        let h = Harness()
        h.state.mic = .undetermined
        h.send(.tapTalk(.b))

        let effects = h.send(.micPermissionChanged(.granted))

        let turn = try XCTUnwrap(h.state.turns.first)
        XCTAssertEqual(turn.direction.wireCode, "de-hu", "the pending speaker, not the default one")
        XCTAssertTrue(effects.contains(.openCapture(turnID: turn.id, direction: turn.direction)))
        XCTAssertNil(h.state.pendingSpeaker)
    }

    func testDismissingTheRationaleStartsNothingAndAsksAgainNextTime() throws {
        let h = Harness()
        h.state.mic = .undetermined
        h.send(.tapTalk(.a))
        h.send(.rationaleDismissed)

        XCTAssertTrue(h.state.turns.isEmpty)
        XCTAssertEqual(h.state.pendingSpeaker, nil)

        let again = h.send(.tapTalk(.a))
        XCTAssertEqual(again, [.presentRationale], "§7.1: the next tap re-opens the sheet")
    }

    func testDeniedPermissionNeverCapturesAndKeepsTheDockDisabled() throws {
        let h = Harness()
        h.state.mic = .denied

        let effects = h.send(.tapTalk(.a))

        XCTAssertEqual(effects, [])
        XCTAssertTrue(h.state.turns.isEmpty)
        XCTAssertEqual(h.state.dockMode, .disabled)
        XCTAssertEqual(h.state.dockCaption().fragments, [.micOff])
        XCTAssertFalse(h.state.talkButtonsEnabled)
    }

    func testRevokingTheMicrophoneMidTurnEndsItWithoutCrashing() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))

        let effects = h.send(.micPermissionChanged(.denied))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .incomplete)
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertTrue(effects.contains(.closeCapture))
        XCTAssertFalse(effects.contains { $0.isTranslationRequest })
    }

    // MARK: one banner slot, ranks 1-8 (delta §1.5)

    /// D11 + delta §1.5: exactly one banner, the highest-ranked true condition, and **no** gap is
    /// reported for precedence any more — the order is the design, not a provisional decision.
    func testTwoSimultaneousConditionsRenderTheHighestRankAndSayWhyInTheCaption() {
        let h = Harness()
        h.state.network = .offline
        h.state.packs = .notInstalled
        h.state.pair = .unavailable

        let effects = h.send(.micPermissionChanged(.denied))

        XCTAssertEqual(h.state.conversationBanner, .pairUnavailable, "rank 1 wins")
        XCTAssertEqual(h.state.conversationBanner?.rank, 1)
        XCTAssertEqual(h.state.dockFragments, [.pair, .micOff, .offline],
                       "nothing is hidden: the caption names every true blocker")
        XCTAssertFalse(effects.gaps.contains(.b2BannerPrecedence), "B2 is closed by D11")
    }

    /// `L01`: the typed fallback is not built, so offline-with-packs must behave exactly like
    /// offline-without-packs. There is no `E2b` banner and no typed entry anywhere (delta §7.4).
    func testOfflineWithPacksIsStillJustOfflineBecauseLocalMTIsUnbuilt() throws {
        let h = Harness()
        h.state.packs = .installed
        h.send(.reachabilityChanged(.offline))

        XCTAssertEqual(h.state.conversationBanner, .offline)
        XCTAssertFalse(h.state.typedEntryAvailable, "L01: no typed entry in this build")
        XCTAssertEqual(h.state.dockMode, .disabled)
    }

    func testOfflineWithoutPacksDisablesSpeechAndOffersNoTypedEntry() throws {
        let h = Harness()
        h.state.packs = .notInstalled
        h.send(.reachabilityChanged(.offline))

        XCTAssertEqual(h.state.dockMode, .disabled)
        XCTAssertEqual(h.state.dockCaption().fragments, [.offline])
        XCTAssertFalse(h.state.typedEntryAvailable)
        XCTAssertEqual(h.state.conversationBanner, .offline)
    }

    // MARK: pair availability (F5)

    func testPairUnavailableDisablesTheDockAndPreservesPriorTurns() throws {
        let h = Harness()
        _ = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")

        h.send(.pairAvailabilityChanged(.unavailable))
        h.state.mic = .granted
        let effects = h.send(.tapTalk(.b))

        XCTAssertEqual(h.state.dockMode, .disabled)
        XCTAssertEqual(h.state.dockCaption().fragments, [.pair])
        XCTAssertEqual(effects, [])
        XCTAssertEqual(h.state.turns.count, 1, "prior turns are untouched")
    }
}
