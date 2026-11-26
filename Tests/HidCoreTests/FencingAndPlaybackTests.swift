import XCTest
@testable import HidCore

/// The acceptance-critical invariants: a cancelled or cleared turn can never be changed by
/// a late callback, playback never creates input, capture never overlaps playback, and the
/// app never resumes on its own. Spec §9, §15 T16–T22/T30–T32, ADR §4 rules 6–8.
final class FencingAndPlaybackTests: XCTestCase {

    // MARK: - B. Cancel and stale results

    func testUserCancelEndsTheWaitWithoutBlamingTheService() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot!"))

        let effects = h.send(.cancelTranslation(id))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .failed)
        XCTAssertEqual(turn.failure, .cancelledByUser)
        XCTAssertNotNil(turn.submittedSourceText, "the source is kept — nothing is deleted")
        XCTAssertNil(turn.targetText)
        XCTAssertFalse(
            try XCTUnwrap(turn.failure).isServiceFailure,
            "B1: a user cancel must not be rendered as 'Translation failed'"
        )
        XCTAssertEqual(try XCTUnwrap(turn.failure).titleKey, .cardNotTranslated)
        XCTAssertTrue(effects.contains(.cancelTranslation(turnID: id)))
        XCTAssertEqual(turn.footer, .cardCancelled, "F1-cancelled carries the approved B1 string")
        XCTAssertTrue(effects.gaps.isEmpty, "B1 is closed by base v1.1.1 §17.2, not a gap")
    }

    func testLateResultForACancelledTurnCannotChangeIt() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot!"))
        h.send(.cancelTranslation(id))

        h.send(.translationSucceeded(turnID: id, text: "Guten Tag!"))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertNil(turn.targetText, "a result for a cancelled turn is discarded, never rendered")
        XCTAssertEqual(turn.phase, .failed)
    }

    func testLateResultForAClearedConversationIsSilent() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.clearConfirmed)
        h.state.toast = nil

        let effects = h.send(.translationSucceeded(turnID: id, text: "Guten Tag!"))

        XCTAssertTrue(h.state.turns.isEmpty, "nothing may resurface after a destructive clear")
        XCTAssertFalse(effects.contains { if case .toast = $0 { return true } else { return false } },
                       "§9.4: a result after Clear is dropped with no toast")
    }

    /// The fence is the turn id, not "the newest card": a late result for an older turn
    /// must never land in a newer one.
    func testLateResultForAnOlderTurnCannotTouchTheNewerTurn() throws {
        let h = Harness()
        let older = try h.startTurn(.a)
        h.send(.partial("Jó napot"))
        h.send(.stopTapped)
        h.send(.cancelTranslation(older))
        h.advance(500)

        let newer = try h.startTurn(.b)
        h.send(.partial("Guten Tag"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: newer, text: "Guten Tag"))

        h.send(.translationSucceeded(turnID: older, text: "DAS GEHÖRT ZUM ALTEN TURN"))

        XCTAssertNil(try XCTUnwrap(h.state.turn(newer)).targetText, "the newer turn is untouched")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(newer)).phase, .translating)
        XCTAssertNil(try XCTUnwrap(h.state.turn(older)).targetText)
    }

    func testClearRemovesEveryTurnAndStopsPlayback() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.audioPrepared(turnID: id))
        h.send(.playTapped(id))

        let effects = h.send(.clearConfirmed)

        XCTAssertTrue(h.state.turns.isEmpty)
        XCTAssertEqual(h.state.playback, .idle)
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertTrue(effects.contains(.stopPlayback))
        XCTAssertTrue(h.state.retiredTurnIDs.contains(id), "the id is retired so a late result stays silent")
    }

    // MARK: - D. Playback never creates input

    func testPlaybackDoesNotCreateATurnAndDisarmsTheMic() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.audioPrepared(turnID: id))
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).audio, .ready)

        let effects = h.send(.playTapped(id))

        XCTAssertEqual(h.state.turns.count, 1, "playing never opens a new turn")
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertEqual(h.state.playback, .playing(id))
        XCTAssertFalse(h.state.talkButtonsVisible, "D6: the talk buttons are absent during playback")
        XCTAssertEqual(h.state.dockMode, .playing(id))
        XCTAssertTrue(effects.contains(.startPlayback(turnID: id, locale: "de-DE")))
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).audio, .playing)
    }

    func testTalkTapDuringPlaybackIsRejected() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.audioPrepared(turnID: id))
        h.send(.playTapped(id))

        let effects = h.send(.tapTalk(.b))

        XCTAssertEqual(effects, [], "capture can never start while audio plays")
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertEqual(h.state.playback, .playing(id))
    }

    func testTalkTapWithinThePlaybackGuardIsRejected() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.audioPrepared(turnID: id))
        h.send(.playTapped(id))
        h.send(.playbackFinished(turnID: id))

        h.state.mic = .granted
        h.advance(100)
        let tooEarly = h.send(.tapTalk(.a))
        XCTAssertEqual(tooEarly, [], "TV-12: no capture within 250 ms of playback ending")
        XCTAssertNil(h.state.activeTurnID)

        h.advance(200)
        h.send(.tapTalk(.a))
        XCTAssertNotNil(h.state.activeTurnID, "after the guard the dock works again")
    }

    func testPlaybackFinishedReturnsTheDockToIdle() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.audioPrepared(turnID: id))
        h.send(.playTapped(id))

        h.send(.playbackFinished(turnID: id))

        XCTAssertEqual(h.state.playback, .idle)
        XCTAssertEqual(h.state.dockMode, .idle)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).audio, .ready, "the turn stays replayable")
        XCTAssertNotNil(h.state.lastPlaybackEndedAt)
    }

    func testStartingPlaybackStopsAnyOtherPlayback() throws {
        let h = Harness()
        let first = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        let second = try h.completeTurn(.b, source: "Guten Tag", target: "Jó napot")
        h.send(.audioPrepared(turnID: first))
        h.send(.audioPrepared(turnID: second))
        h.send(.playTapped(first))
        h.advance(300) // §6.4 tap cooldown: two play taps are never 250 ms apart

        let effects = h.send(.playTapped(second))

        XCTAssertEqual(h.state.playback, .playing(second))
        XCTAssertTrue(effects.contains(.startPlayback(turnID: second, locale: "hu-HU")))
        XCTAssertEqual(try XCTUnwrap(h.state.turn(first)).audio, .ready, "the other turn returns to rest")
    }

    func testPauseReturnsToDoneAndKeepsTheTurnReplayable() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.audioPrepared(turnID: id))
        h.send(.playTapped(id))

        h.send(.pauseTapped)

        XCTAssertEqual(h.state.playback, .idle)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).audio, .ready)
    }

    // MARK: - E. Background and interruption never auto-resume

    func testBackgroundingEndsTheTurnAsIncompleteWithoutTranslating() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))

        let effects = h.send(.backgrounded)

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .incomplete)
        XCTAssertEqual(turn.footer, .cardTurnEndedLeft)
        XCTAssertFalse(effects.contains { $0.isTranslationRequest }, "no translation is requested")
        XCTAssertTrue(effects.contains(.sendCancel(turnID: id, reason: .background)))
        XCTAssertNil(h.state.activeTurnID)
    }

    func testInterruptionCancelsTheTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.b)
        h.send(.partial("Guten Tag"))

        h.send(.interrupted(.interruption))

        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).footer, .cardTurnEndedInterruption)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .incomplete)
    }

    func testForegroundingNeverRestoresCaptureOrStartsATurn() throws {
        let h = Harness()
        _ = try h.startTurn(.a)
        h.send(.backgrounded)
        let turnsAfterBackground = h.state.turns.count

        let effects = h.send(.foregrounded)

        XCTAssertNil(h.state.activeTurnID, "§9.3: the dock always comes back idle")
        XCTAssertEqual(h.state.playback, .idle)
        XCTAssertEqual(h.state.turns.count, turnsAfterBackground)
        XCTAssertEqual(effects, [], "no capture session is ever restored automatically")
    }

    // MARK: - F. Network loss

    func testMidTurnNetworkLossFailsImmediatelyWithNoConnection() throws {
        let h = Harness()
        let done = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        let active = try h.startTurn(.b)
        h.send(.partial("Guten Tag"))
        h.send(.stopTapped)

        let effects = h.send(.reachabilityChanged(.offline))

        let turn = try XCTUnwrap(h.state.turn(active))
        XCTAssertEqual(turn.phase, .failed)
        XCTAssertEqual(turn.failure, .noConnection)
        XCTAssertEqual(turn.footer, .errorNoConnection)
        XCTAssertFalse(effects.contains { $0.isTranslationRequest }, "no spinner-then-error theatre")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(done)).targetText, "Guten Tag!",
                       "completed turns are never corrupted by a later failure")
    }

    func testRecoveryAfterNetworkReturnsAllowsTheNextTurn() throws {
        let h = Harness()
        _ = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")
        h.send(.reachabilityChanged(.offline))
        XCTAssertEqual(h.state.dockMode, .disabled)
        XCTAssertEqual(h.state.dockCaption().fragments, [.offline])
        h.state.mic = .granted
        XCTAssertEqual(h.send(.tapTalk(.b)), [], "offline without packs never captures")

        let effects = h.send(.reachabilityChanged(.online))

        XCTAssertEqual(h.state.network, .online)
        XCTAssertEqual(h.state.dockMode, .idle)
        XCTAssertEqual(h.state.turns.count, 1, "prior turns survive the outage")
        XCTAssertTrue(effects.contains { if case .diagnostic = $0 { return true } else { return false } })
    }
}

extension Array where Element == Effect {
    var gaps: [SpecGapID] { compactMap(\.gap) }
}
