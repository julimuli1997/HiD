import XCTest
@testable import HidCore

/// Turn lifecycle: spec §3 state chart, §4 states, §15 T1–T14, ADR §4 rules 1–4.
final class TurnLifecycleTests: XCTestCase {

    // MARK: T1 — talk tap with permission starts exactly one turn

    func testTalkTapWithPermissionStartsOneTurnInTheLockedDirection() throws {
        let h = Harness()
        h.state.mic = .granted

        let effects = h.send(.tapTalk(.a))

        XCTAssertEqual(h.state.turns.count, 1, "one tap creates one card")
        let turn = try XCTUnwrap(h.state.turns.first)
        XCTAssertEqual(turn.phase, .listening)
        XCTAssertEqual(turn.direction, Direction(speaker: .a))
        XCTAssertEqual(turn.direction.wireCode, "hu-de", "direction is fixed by the tapped button")
        XCTAssertEqual(h.state.activeTurnID, turn.id)
        XCTAssertEqual(h.state.dockMode, .capturing(turn.id))

        XCTAssertTrue(effects.contains(.openCapture(turnID: turn.id, direction: turn.direction)))
        XCTAssertTrue(effects.contains(.sendStart(turnID: turn.id, direction: turn.direction)))
        XCTAssertFalse(effects.contains { $0.isTranslationRequest }, "nothing is translated before Stop")
    }

    func testSecondTalkTapIsIgnoredWhileATurnIsRunning() throws {
        let h = Harness()
        let first = try h.startTurn(.a)

        let effects = h.send(.tapTalk(.b))

        XCTAssertEqual(h.state.turns.count, 1, "one active turn per connection (ADR §4 rule 1)")
        XCTAssertEqual(h.state.activeTurnID, first)
        XCTAssertEqual(effects, [], "a second start must not be sent")
    }

    /// D2: speaker B is the German speaker; the pair flips but never auto-detects.
    func testSpeakerBUsesGermanToHungarian() throws {
        let h = Harness()
        _ = try h.startTurn(.b)

        let turn = try XCTUnwrap(h.state.turns.first)
        XCTAssertEqual(turn.direction.wireCode, "de-hu")
        XCTAssertEqual(turn.accessibilityLanguage, "de-DE")
        XCTAssertEqual(turn.targetAccessibilityLanguage, "hu-HU")
    }

    // MARK: D3 / ADR §4 rule 3 — partials are provisional and never translated

    func testPartialIsProvisionalAndNeverRequestsTranslation() throws {
        let h = Harness()
        let id = try h.startTurn(.a)

        let effects = h.send(.partial("Jó napot!"))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.sourceText, "Jó napot!")
        XCTAssertTrue(turn.isProvisional, "text is revisable while listening")
        XCTAssertNil(turn.targetText)
        XCTAssertFalse(effects.contains { $0.isTranslationRequest }, "a partial is never translated")

        h.send(.partial("Jó napot! Hogyan"))
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).sourceText, "Jó napot! Hogyan", "each partial replaces the last")
        XCTAssertNil(try XCTUnwrap(h.state.turn(id)).targetText)
    }

    func testPartialIsIgnoredWhenNoTurnIsCapturing() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot!"))
        h.send(.stopTapped)

        h.send(.partial("late words"))

        XCTAssertEqual(
            try XCTUnwrap(h.state.turn(id)).sourceText, "Jó napot!",
            "a partial after Stop cannot rewrite the frozen source"
        )
    }

    // MARK: T6 / T7 — Stop freezes the source and ends the turn exactly once

    func testStopFreezesSourceAndSendsExactlyOneEnd() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot! Hogyan jutok a főpályaudvarra?"))

        let effects = h.send(.stopTapped)

        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .translating)
        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).isProvisional, "the caret/size signal switches at Stop")
        XCTAssertNil(h.state.activeTurnID, "the dock returns to idle as capture stops")
        XCTAssertEqual(effects.filter { if case .sendEnd = $0 { return true } else { return false } }.count, 1)
        XCTAssertTrue(effects.contains(.sendEnd(turnID: id, reason: .stop)))
        XCTAssertEqual(effects.filter(\.isTranslationRequest).count, 0,
                       "the cloud turn is translated by the broker stream, not by the client")
    }

    /// The committed final is the only text that may be translated, exactly once
    /// (D3, ADR §4 rule 3/4) — asserted on the client-route path where the app sends it.
    func testCommittedFinalIsTranslatedExactlyOnceOnTheClientRoute() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        // A speech turn starts on the broker-stream route; the client route is what `Retry` uses,
        // so the test switches it after the turn exists (openTurn resets it).
        h.state.translationRoute = .client
        h.send(.partial("Köszönöm"))
        h.send(.stopTapped)

        let first = h.send(.asrFinal(turnID: id, text: "Köszönöm!"))
        let duplicate = h.send(.asrFinal(turnID: id, text: "Köszönöm!"))

        let requests = first.filter(\.isTranslationRequest)
        XCTAssertEqual(requests.count, 1)
        guard case .requestTranslation(let turnID, let text, let direction) = requests[0] else {
            return XCTFail("expected a translation request")
        }
        XCTAssertEqual(turnID, id)
        XCTAssertEqual(text, "Köszönöm!", "the committed final, not a partial")
        XCTAssertEqual(direction.wireCode, "hu-de")
        XCTAssertEqual(duplicate.filter(\.isTranslationRequest).count, 0,
                       "ADR §4 rule 4: exactly one logical final per stage")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).sourceText, "Köszönöm!")
    }

    // MARK: T14 — success

    func testTranslationSuccessRendersTargetAndDoesNotAutoplay() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot!"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot!"))

        let effects = h.send(.translationSucceeded(turnID: id, text: "Guten Tag!"))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .done)
        XCTAssertEqual(turn.targetText, "Guten Tag!")
        XCTAssertEqual(turn.audio, .none)
        XCTAssertNotNil(turn.submittedSourceText)
        XCTAssertFalse(
            effects.contains { $0.isPrepareSpeech },
            "D5: autoplay is off by default — no audio until an explicit tap"
        )
    }

    func testAutoplayEnabledPreparesSpeechForTheTargetLocale() throws {
        let h = Harness()
        h.state.autoplay = true
        let id = try h.startTurn(.b)
        h.send(.partial("Guten Tag"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Guten Tag"))

        let effects = h.send(.translationSucceeded(turnID: id, text: "Jó napot"))

        guard case .prepareSpeech(let turnID, let text, let locale)? = effects.first(where: { $0.isPrepareSpeech }) else {
            return XCTFail("autoplay on must prepare speech")
        }
        XCTAssertEqual(turnID, id)
        XCTAssertEqual(text, "Jó napot")
        XCTAssertEqual(locale, "hu-HU", "the target locale, never the source or the UI language")
    }

    /// §9.4 "Two results for the same turn id: first wins, second dropped."
    func testDuplicateTranslationResultIsDropped() throws {
        let h = Harness()
        let id = try h.completeTurn(.a, source: "Jó napot!", target: "Guten Tag!")

        h.send(.translationSucceeded(turnID: id, text: "Guten Tag! (doppelt)"))

        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).targetText, "Guten Tag!")
    }

    // MARK: §4.8 ordering

    func testTurnsAreOrderedByCaptureStartNotByCompletion() throws {
        let h = Harness()
        let slow = try h.startTurn(.a)
        h.send(.partial("Jó napot!"))
        h.send(.stopTapped)
        h.advance(1_000)

        // The first turn is still translating; a second turn starts and completes first.
        let fast = try h.startTurn(.b)
        h.send(.partial("Guten Tag"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: fast, text: "Guten Tag"))
        h.send(.translationSucceeded(turnID: fast, text: "Jó napot"))
        h.send(.asrFinal(turnID: slow, text: "Jó napot!"))
        h.send(.translationSucceeded(turnID: slow, text: "Guten Tag!"))

        XCTAssertEqual(h.turnIDs, [slow, fast], "the late result fills its own card, never the newest")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(slow)).targetText, "Guten Tag!")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(fast)).targetText, "Jó napot")
    }
}
