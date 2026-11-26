import XCTest
@testable import HidCore

/// QC reproduction `QCLocalPartialFreeTests` (t_f09d4914), **route-aware**.
///
/// The three scenarios are the QC probe's own; only the third assertion is expressed for the
/// route the local pipeline actually uses. On `wss://…/v1/conversation` the broker translates
/// inside the stream (`asr.final` → `mt.final`, `app/turns.py`), so the client must emit **zero**
/// `requestTranslation` effects there; the `.client` route is `Retry`/typed only. The QC probe
/// asserted `1`, which can only hold on the client route — it reported `0` on 1.1 (5) for a
/// different reason (the final was dropped as stale).
///
/// Kept out of the candidate tree on purpose: this is QC evidence, not shipped test code.
final class QCLocalPartialFreeRouteAwareTests: XCTestCase {

    /// A long turn (4.2 s): past the 3 s hint. Stop must finalize, not label the card "Nothing heard".
    func testLongPartialFreeTurnSurvivesStop() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(1_500)
        h.advance(1_500)
        h.advance(1_200)

        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).hasContent,
                       "precondition: no partial reached the client")

        _ = h.send(.stopTapped)

        let turn = try XCTUnwrap(h.state.turn(id), "the turn must still exist after Stop")
        XCTAssertEqual(turn.phase, .translating,
                       "a turn whose audio was streamed must be finalized, not labelled 'Nothing heard'")
    }

    /// A short turn (1.9 s, the German fixture): below the silence hint.
    func testShortPartialFreeTurnIsNotDiscarded() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(1_900)

        _ = h.send(.stopTapped)

        XCTAssertNotNil(h.state.turn(id), "a partial-free turn must not be discarded as 'no words'")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .translating)
    }

    /// The final still has to reach the card, and the broker's `mt.final` completes it.
    func testPartialFreeFinalIsStillTranslated() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(2_000)
        h.send(.stopTapped)

        let final = h.send(.asrFinal(turnID: id, text: "Ich möchte kein Kaffee, danke."))

        XCTAssertEqual(final.filter(\.isTranslationRequest).count, 0,
                       "broker-stream route: the broker translates, the client must not re-request")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).sourceText, "Ich möchte kein Kaffee, danke.")

        h.send(.translationSucceeded(turnID: id, text: "Nem kérek kávét, köszönöm."))
        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .done)
        XCTAssertEqual(turn.targetText, "Nem kérek kávét, köszönöm.",
                       "the partial-free turn renders a translation")
    }

    /// The same shape on the **client** route (typed / `Retry`): exactly one translation request.
    func testPartialFreeFinalIsTranslatedOnTheClientRoute() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.state.translationRoute = .client
        h.advance(2_000)
        h.send(.stopTapped)

        let final = h.send(.asrFinal(turnID: id, text: "Ich möchte kein Kaffee, danke."))

        XCTAssertEqual(final.filter(\.isTranslationRequest).count, 1,
                       "the committed final must be translated exactly once on the client route")
    }
}
