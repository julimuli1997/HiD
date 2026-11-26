import XCTest
@testable import HidCore

/// The client-side voice-activity gate: the debounce, the pre-roll, the trailing-silence
/// end, the no-speech timeout and the PCM cap. Client adapter §2 vectors TV-01…TV-05.
final class VADGateTests: XCTestCase {

    private func voiced(_ gate: inout VADGate, _ count: Int) -> [GateDecision] {
        (0..<count).map { _ in gate.consume(frameIsVoiced: true) }
    }

    private func silent(_ gate: inout VADGate, _ count: Int) -> [GateDecision] {
        (0..<count).map { _ in gate.consume(frameIsVoiced: false) }
    }

    // TV-01: a frame is 20 ms = 640 bytes at 16 kHz mono PCM16.
    func testFrameGeometry() {
        let gate = VADGate()
        XCTAssertEqual(gate.config.frameBytes, 640)
        XCTAssertEqual(gate.config.frameMS, 20)
        XCTAssertEqual(gate.config.pcmCapFrames, 1_000, "640 000 B / 640 B = 1000 frames = 20 s")
    }

    // TV-02: two voiced frames of the last five do not open the turn.
    func testTwoVoicedFramesOfFiveKeepTheGateClosed() {
        var gate = VADGate()
        _ = silent(&gate, 3)
        let decisions = voiced(&gate, 2)

        XCTAssertEqual(gate.isOpen, false)
        XCTAssertEqual(gate.framesEmitted, 0, "nothing is uploaded before the debounce is satisfied")
        XCTAssertTrue(decisions.allSatisfy { $0 == .buffering || $0 == .ignoring })
    }

    // TV-03: three voiced frames of the last five open it, including the pre-roll.
    func testThreeVoicedFramesOpenTheGateWithPreRoll() {
        var gate = VADGate()
        _ = silent(&gate, 8)

        let decision = voiced(&gate, 3).last

        XCTAssertEqual(gate.isOpen, true)
        guard case .opened(let preRollFrames)? = decision else {
            return XCTFail("third voiced frame must open the gate, got \(String(describing: decision))")
        }
        XCTAssertEqual(preRollFrames, 10, "200 ms of pre-roll is included in the first upload")
        XCTAssertEqual(gate.framesEmitted, 11, "10 pre-roll frames + the opening frame")
    }

    func testPreRollNeverExceedsTwoHundredMilliseconds() {
        var gate = VADGate()
        _ = silent(&gate, 40)   // far more than the 10-frame ring buffer
        _ = voiced(&gate, 3)

        XCTAssertEqual(gate.framesEmitted, 11, "the ring buffer is bounded at 200 ms")
    }

    // TV-04, owner-overridden 2026-11-26 (twice): 5000 ms of trailing silence ends the turn.
    // The contract pins 360 ms — shorter than a breath pause — and the owner wanted to be able to
    // think mid-sentence, so the endpoint is now a fallback rather than an interaction.
    func testTrailingSilenceEndsTheTurn() {
        var gate = VADGate()
        _ = silent(&gate, 2)
        _ = voiced(&gate, 3)
        XCTAssertTrue(gate.isOpen)

        let decisions = silent(&gate, 250)   // 250 × 20 ms = 5000 ms

        XCTAssertEqual(decisions.last, .ended(.vad))
        XCTAssertFalse(gate.isOpen)
        XCTAssertTrue(gate.hasEnded)
    }

    func testASpeakingPauseDoesNotEndTheTurn() {
        var gate = VADGate()
        _ = voiced(&gate, 3)

        _ = silent(&gate, 240)   // 4800 ms — a hesitation, a look at the listener, a translation pause
        XCTAssertTrue(gate.isOpen, "a five-second pause is still a pause, not the end of the turn")

        let decisions = silent(&gate, 10)   // 5000 ms in total — now it ends
        XCTAssertEqual(decisions.last, .ended(.vad))
    }

    // TV-05: five seconds without a voiced frame discards the turn with zero frames sent.
    func testNoSpeechTimeoutDiscardsWithoutSending() {
        var gate = VADGate()
        let decisions = silent(&gate, 250)  // 5 000 ms

        XCTAssertEqual(decisions.last, .discarded)
        XCTAssertEqual(gate.framesEmitted, 0, "no audio is uploaded for a silent turn")
        XCTAssertFalse(gate.isOpen)
    }

    // TV-01 / TV-22: the client stops at 1000 frames, never relying on the broker's 413.
    func testPCMCapStopsCaptureAtOneThousandFrames() {
        var gate = VADGate()
        _ = voiced(&gate, 3)

        var decisions: [GateDecision] = []
        for _ in 0..<1_100 { decisions.append(gate.consume(frameIsVoiced: true)) }

        XCTAssertTrue(decisions.contains(.capped))
        XCTAssertEqual(gate.framesEmitted, 1_000, "the client never uploads the 1001st frame")
        XCTAssertFalse(gate.isOpen)
    }

    func testGateReportsBytesForTheCap() {
        var gate = VADGate()
        XCTAssertEqual(gate.bytesEmitted, 0)
        // Cold start: only the three frames that voted are in the ring, so the first
        // upload is 3 pre-roll frames + the opening frame.
        _ = voiced(&gate, 3)
        XCTAssertEqual(gate.framesEmitted, 4)
        XCTAssertEqual(gate.bytesEmitted, 4 * 640)
    }
}
