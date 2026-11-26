import XCTest
@testable import HidCore

/// Delta 1 of `docs/SPEECH-V1-LOCAL-DELTA.md` — the client has to survive an ASR stage that
/// never emits `asr.partial`.
///
/// `Turn.hasContent` used to mean "the server has produced text". Local full-turn ASR produces
/// text only *after* `end`, so the shipped machine showed the 3 s silence hint over live
/// speech, then discarded the turn as "nothing heard" and dropped the real `asr.final` as
/// stale. Client-owned truth — the frames the client's own VAD gate released for upload —
/// fixes that without inventing any text and without a protocol change.
final class PartialFreeCaptureTests: XCTestCase {

    /// The ≥3-frame / 60 ms rule is the *gate's* debounce; the machine must not hold a second,
    /// drifting copy of it.
    func testTheSixtyMillisecondOpenRuleLivesInTheGate() {
        let config = VADGate.Config()
        XCTAssertEqual(config.openVotes, 3)
        XCTAssertEqual(config.openVotes * config.frameMS, 60, "3 of 5 frames = 60 ms")
    }

    /// Feeds a real `VADGate` and forwards exactly what `AudioCapture` forwards: one voiced
    /// frame per frame the gate released for upload.
    private func speak(_ h: Harness, gate: inout VADGate, frames: Int, silentRun: Int = 0) {
        for _ in 0 ..< silentRun { _ = gate.consume(frameIsVoiced: false) }
        for _ in 0 ..< frames {
            switch gate.consume(frameIsVoiced: true) {
            case .opened, .sending:
                h.send(.captureVoiced(frames: 1))
            default:
                break
            }
        }
    }

    // MARK: the turn that used to be lost

    func testVoicedFramesWithoutPartialsKeepTheTurnAndAcceptTheFinal() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        var gate = VADGate()

        speak(h, gate: &gate, frames: 200, silentRun: 8)     // room tone, then 4 s of speech
        h.advance(3_000)

        var turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertTrue(turn.hasContent, "frames the gate released are content")
        XCTAssertEqual(turn.sourceText, "", "no text is fabricated while listening")
        XCTAssertFalse(turn.silenceHintVisible, "the 3 s hint cannot fire over live speech")
        XCTAssertEqual(turn.phase, .listening)

        let stop = h.send(.stopTapped)

        XCTAssertTrue(stop.contains(.sendEnd(turnID: id, reason: .stop)),
                      "Stop must end the turn instead of cancelling it")
        XCTAssertEqual(stop.gaps, [], "B6 \"nothing heard\" is never reached for a voiced turn")
        turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .translating, "the turn goes to S4 with an empty source line")

        let final = h.send(.asrFinal(turnID: id, text: "Jó napot, hogyan jutok a főpályaudvarra?"))
        XCTAssertFalse(final.contains(where: \.isStaleDrop),
                       "the broker's real asr.final must be accepted, not dropped as stale")
        turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.sourceText, "Jó napot, hogyan jutok a főpályaudvarra?")
        XCTAssertEqual(turn.submittedSourceText, "Jó napot, hogyan jutok a főpályaudvarra?")

        h.send(.translationSucceeded(turnID: id, text: "Guten Tag, wie komme ich zum Hauptbahnhof?"))
        turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .done)
        XCTAssertEqual(turn.targetText, "Guten Tag, wie komme ich zum Hauptbahnhof?")
    }

    /// The ceiling path decides `end` vs `cancel` on the same truth.
    func testTheCeilingAutoStopsAVoicedTurnWithEndNotCancel() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        var gate = VADGate()
        speak(h, gate: &gate, frames: 50)

        h.advance(60_100)
        let effects = h.effects

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .translating, "a voiced 60 s turn continues into S3")
        XCTAssertTrue(turn.stoppedAtCeiling)
        XCTAssertTrue(effects.contains(.sendEnd(turnID: id, reason: .stop)))
        XCTAssertFalse(effects.contains(.sendCancel(turnID: id, reason: .user)),
                       "a voiced turn is never cancelled for having no text yet")
    }

    // MARK: what must not regress

    func testASubThresholdTapStillDiscardsTheTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        var gate = VADGate()

        // Two voiced frames of the last five: below the gate's 3-of-5 debounce, so nothing is
        // released — and the app therefore never tells the machine that anything was heard.
        _ = gate.consume(frameIsVoiced: true)
        _ = gate.consume(frameIsVoiced: true)
        XCTAssertFalse(gate.isOpen)
        XCTAssertEqual(gate.framesEmitted, 0, "a closed gate uploads nothing")

        h.advance(100)
        let stop = h.send(.stopTapped)

        XCTAssertNil(h.state.turn(id), "T10: a tap with nothing in it leaves no card")
        XCTAssertTrue(h.state.retiredTurnIDs.contains(id))
        XCTAssertTrue(stop.contains(.sendCancel(turnID: id, reason: .user)))
    }

    func testTheSilenceHintStillArrivesAfterThreeSecondsOfTrueSilence() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        var gate = VADGate()
        _ = gate.consume(frameIsVoiced: false)      // room tone is not speech

        h.advance(2_900)
        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).silenceHintVisible)

        h.advance(200)
        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertTrue(turn.silenceHintVisible, "§4.6: 3 s without words is an invitation")
        XCTAssertFalse(turn.hasContent)
    }

    func testAReleasedFrameClearsAnAlreadyVisibleSilenceHint() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.advance(3_100)
        XCTAssertTrue(try XCTUnwrap(h.state.turn(id)).silenceHintVisible)

        var gate = VADGate()
        speak(h, gate: &gate, frames: 3, silentRun: 5)

        XCTAssertFalse(try XCTUnwrap(h.state.turn(id)).silenceHintVisible,
                       "the hint is an invitation, not a state — the first released frame ends it")
    }

    /// A counter that only ever grows inside one turn: the next turn starts at zero.
    func testTheVoicedCounterBelongsToItsOwnTurn() throws {
        let h = Harness()
        var gate = VADGate()
        let first = try h.startTurn(.a)
        speak(h, gate: &gate, frames: 20)
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: first, text: "Jó napot"))
        h.send(.translationSucceeded(turnID: first, text: "Guten Tag"))
        h.advance(300)

        let second = try h.startTurn(.b)
        XCTAssertEqual(try XCTUnwrap(h.state.turn(second)).capturedVoicedFrames, 0)
        XCTAssertFalse(try XCTUnwrap(h.state.turn(second)).hasContent)
    }
}

extension Effect {
    /// The diagnostic the machine emits when it drops a result for a turn that is no longer live.
    var isStaleDrop: Bool {
        if case .diagnostic(let event) = self, event.name == .turnStaleDropped { return true }
        return false
    }
}
