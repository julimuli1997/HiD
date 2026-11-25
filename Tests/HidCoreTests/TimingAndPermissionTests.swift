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

    func testStopAfterTheSilenceHintFollowsTheGapPolicy() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(3_500)

        let effects = h.send(.stopTapped)

        let turn = try XCTUnwrap(h.state.turn(id), "the provisional policy keeps the card")
        XCTAssertEqual(turn.phase, .incomplete)
        XCTAssertEqual(turn.footer, .cardNothingHeard)
        XCTAssertEqual(effects.gaps, [.b6StopWithoutWords], "B6 is reported, not silently decided")
    }

    func testDropSilentlyPolicyRemovesTheCardAndStillReportsTheGap() throws {
        let h = Harness(env: HidRuntimeEnvironment(policy: SpecGapPolicy(b6NoWordsStop: .dropSilently)))
        let id = try h.startTurn(.a)
        h.advance(3_500)

        let effects = h.send(.stopTapped)

        XCTAssertNil(h.state.turn(id))
        XCTAssertEqual(effects.gaps, [.b6StopWithoutWords])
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
        XCTAssertEqual(h.state.dock, .disabled(.micDenied))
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

    // MARK: B2 banner precedence

    func testTwoSimultaneousConditionsUseTheProvisionalOrderAndReportTheGap() {
        let h = Harness()
        h.state.network = .offline
        h.state.packs = .notInstalled
        h.state.pair = .unavailable

        let effects = h.send(.micPermissionChanged(.denied))

        let selection = h.state.bannerSelection(h.machine.env.policy)
        XCTAssertTrue(selection.competing, "three conditions are true at once")
        XCTAssertEqual(selection.banner, .pairUnavailable, "provisional order: pair > mic > network")
        XCTAssertTrue(effects.gaps.contains(.b2BannerPrecedence))
    }

    func testOfflineWithPacksUpgradesTheBannerToTheTypedVariant() throws {
        let h = Harness()
        h.state.packs = .installed
        h.send(.reachabilityChanged(.offline))

        let selection = h.state.bannerSelection(h.machine.env.policy)
        XCTAssertEqual(selection.banner, .offlineTyped)
        XCTAssertFalse(selection.competing, "one condition is not a precedence question")
        XCTAssertTrue(h.state.typedEntryAvailable, "§8.2: both packs installed unlocks typed entry")
        XCTAssertEqual(h.state.dock, .idle, "with packs the dock is not disabled for the typed path")
    }

    func testOfflineWithoutPacksDisablesSpeechAndOffersNoTypedEntry() throws {
        let h = Harness()
        h.state.packs = .notInstalled
        h.send(.reachabilityChanged(.offline))

        XCTAssertEqual(h.state.dock, .disabled(.offline))
        XCTAssertFalse(h.state.typedEntryAvailable)
        XCTAssertEqual(h.state.bannerSelection(h.machine.env.policy).banner, .offlineNoPacks)
    }

    // MARK: pair availability (F5)

    func testPairUnavailableDisablesTheDockAndPreservesPriorTurns() throws {
        let h = Harness()
        _ = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")

        h.send(.pairAvailabilityChanged(.unavailable))
        h.state.mic = .granted
        let effects = h.send(.tapTalk(.b))

        XCTAssertEqual(h.state.dock, .disabled(.pairUnavailable))
        XCTAssertEqual(effects, [])
        XCTAssertEqual(h.state.turns.count, 1, "prior turns are untouched")
    }
}
