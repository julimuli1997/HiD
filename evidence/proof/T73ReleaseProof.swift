import XCTest
@testable import HidCore

/// QC reproduction (t_73f156fd) of the shipped client against the **deployed local broker**,
/// which emits no `asr.partial` (ADR-003 §8.1). Nothing in the candidate is modified: the test
/// only drives the public reducer the way the app does.
///
/// Expected on the fixed tree (`main` @ 8fb1726): both tests pass, because `Turn.hasContent`
/// counts gate-released frames. Expected on this candidate (1.1 (5)): the first test FAILS,
/// i.e. a correct server answer is never rendered.
final class T73ReleaseProof: XCTestCase {

    /// Realistic turn: ~3.5 s of speech, broker sends no partials, user taps Stop.
    /// The broker *does* answer `asr.final`/`mt.final` — the client must still translate it.
    func testPartialFreeTurnStillProducesATranslation() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(3_500)                       // speaking; no `.partial` arrives (local ASR)
        let stopEffects = h.send(.stopTapped)

        XCTAssertTrue(stopEffects.contains(.sendEnd(turnID: id, reason: .stop)),
                      "Stop must ask the broker to finalize; got \(stopEffects)")
        // The card must be in a state that will accept the broker's final.
        let phaseAtStop = try XCTUnwrap(h.state.turn(id)).phase
        XCTAssertTrue(phaseAtStop.isTranslating,
                      "after Stop the turn must be .translating, was \(phaseAtStop)")

        // The broker's real answer (transcript of E-HU-01 recorded on the live service).
        h.send(.asrFinal(turnID: id, text: "Jó napot szeretnék egy kávét kérni."))
        let translated = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(translated.sourceText, "Jó napot szeretnék egy kávét kérni.",
                       "the committed transcript must be shown")
        XCTAssertNotEqual(translated.reasonKey, .cardNothingHeard)
    }

    /// Control: the same shape *with* one partial (the cloud behaviour) must pass on both trees,
    /// so a failure above is attributable to the missing partials and not to the harness.
    func testWithOnePartialTheSameTurnCompletes() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(1_200)
        h.send(.partial("Jó napot szeretnék"))
        h.advance(2_000)
        let stopEffects = h.send(.stopTapped)
        XCTAssertTrue(stopEffects.contains(.sendEnd(turnID: id, reason: .stop)))
        h.send(.asrFinal(turnID: id, text: "Jó napot szeretnék egy kávét kérni."))
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).sourceText, "Jó napot szeretnék egy kávét kérni.")
    }
}
