import XCTest
@testable import HidCore

/// Wire codecs: client control frames must match the schema exactly (the broker rejects
/// unknown fields), server events must decode strictly, and the fence must drop anything
/// out of order or for a dead turn.
final class WireCodecTests: XCTestCase {

    private let turnID = TurnID(raw: UUID(uuidString: "5C3F4B7E-1D2A-4F8B-9C11-2B3D4E5F6A70")!)

    // MARK: client → broker

    func testStartFrameHasExactlyTheSchemaFields() throws {
        let control = ClientControl.start(turnID: turnID, seq: 1, direction: Direction(speaker: .a))
        let object = control.jsonObject()

        XCTAssertEqual(Set(object.keys), ["v", "type", "turnId", "seq", "direction", "sampleRate", "format", "channels"])
        XCTAssertEqual(object["v"] as? Int, 1)
        XCTAssertEqual(object["type"] as? String, "start")
        XCTAssertEqual(object["turnId"] as? String, turnID.raw.uuidString.lowercased())
        XCTAssertEqual(object["seq"] as? Int, 1)
        XCTAssertEqual(object["direction"] as? String, "hu-de")
        XCTAssertEqual(object["sampleRate"] as? Int, 16_000)
        XCTAssertEqual(object["format"] as? String, "pcm_s16le")
        XCTAssertEqual(object["channels"] as? Int, 1)
    }

    func testEndAndCancelFramesMatchTheSchema() throws {
        let end = ClientControl.end(turnID: turnID, seq: 2, reason: .vad).jsonObject()
        XCTAssertEqual(Set(end.keys), ["v", "type", "turnId", "seq", "reason"])
        XCTAssertEqual(end["type"] as? String, "end")
        XCTAssertEqual(end["reason"] as? String, "vad")
        XCTAssertEqual(end["seq"] as? Int, 2)

        let cancel = ClientControl.cancel(turnID: turnID, seq: 3, reason: .background).jsonObject()
        XCTAssertEqual(Set(cancel.keys), ["v", "type", "turnId", "seq", "reason"])
        XCTAssertEqual(cancel["type"] as? String, "cancel")
        XCTAssertEqual(cancel["reason"] as? String, "background")
    }

    func testClientSequenceIsStrictlyIncreasingPerConnection() {
        var sequence = ClientSequence()
        XCTAssertEqual(sequence.take(), 1)
        XCTAssertEqual(sequence.take(), 2)
        XCTAssertEqual(sequence.take(), 3)
    }

    func testEncodedDataIsValidJSON() throws {
        let data = try ClientControl.start(turnID: turnID, seq: 1, direction: Direction(speaker: .b)).jsonData()
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(decoded["direction"] as? String, "de-hu")
    }

    // MARK: broker → client

    private func decode(_ json: String) throws -> ServerEvent {
        try ServerEvent.decode(Data(json.utf8))
    }

    func testDecodesReady() throws {
        let event = try decode("""
        {"v":1,"type":"ready","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":1,"direction":"hu-de",
         "sourceLocale":"hu-HU","targetLocale":"de-DE","frameBytes":640,"pcmCapBytes":640000,
         "asrFinalDeadlineMs":1500,"mtDeadlineMs":1000,"providerMode":"fixture"}
        """)
        guard case .ready(let id, let seq, let direction, let source, let target, let mode) = event else {
            return XCTFail("expected ready, got \(event)")
        }
        XCTAssertEqual(id, turnID)
        XCTAssertEqual(seq, 1)
        XCTAssertEqual(direction, Direction(speaker: .a))
        XCTAssertEqual(source, "hu-HU")
        XCTAssertEqual(target, "de-DE")
        XCTAssertEqual(mode, "fixture")
    }

    func testDecodesPartialFinalAndMtFinal() throws {
        let partial = try decode("""
        {"v":1,"type":"asr.partial","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":2,
         "text":"Jó napot","segmentIndex":0,"mutable":true}
        """)
        guard case .partial(_, let seq, let text, let segment) = partial else { return XCTFail("partial") }
        XCTAssertEqual(seq, 2)
        XCTAssertEqual(text, "Jó napot")
        XCTAssertEqual(segment, 0)

        let final = try decode("""
        {"v":1,"type":"asr.final","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":3,
         "text":"Jó napot!","sourceLocale":"hu-HU","segmentCount":1,"asrLatencyMs":420}
        """)
        guard case .asrFinal(_, _, let finalText, let locale, let count, let latency) = final else {
            return XCTFail("asr.final")
        }
        XCTAssertEqual(finalText, "Jó napot!")
        XCTAssertEqual(locale, "hu-HU")
        XCTAssertEqual(count, 1)
        XCTAssertEqual(latency, 420)

        let mt = try decode("""
        {"v":1,"type":"mt.final","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":4,
         "text":"Guten Tag!","sourceLocale":"hu-HU","targetLocale":"de-DE","engine":"fixture",
         "mtLatencyMs":210,"mtAttempts":1}
        """)
        guard case .mtFinal(_, _, let mtText, let engine, let mtLatency, let attempts) = mt else {
            return XCTFail("mt.final")
        }
        XCTAssertEqual(mtText, "Guten Tag!")
        XCTAssertEqual(engine, "fixture")
        XCTAssertEqual(mtLatency, 210)
        XCTAssertEqual(attempts, 1)
    }

    func testDecodesErrorWithAndWithoutTurnID() throws {
        let withTurn = try decode("""
        {"v":1,"type":"error","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":5,
         "code":"mt.timeout","stage":"mt","message":"Translation did not complete","retryable":true}
        """)
        guard case .error(let code, let stage, let id, let seq, _, let retryable) = withTurn else {
            return XCTFail("error")
        }
        XCTAssertEqual(code, .mtTimeout)
        XCTAssertEqual(stage, "mt")
        XCTAssertEqual(id, turnID)
        XCTAssertEqual(seq, 5)
        XCTAssertTrue(retryable)

        let withoutTurn = try decode("""
        {"v":1,"type":"error","turnId":null,"seq":6,"code":"limit.rate","stage":"limit",
         "message":"Rate limit exceeded","retryable":true}
        """)
        guard case .error(let code2, _, let id2, _, _, _) = withoutTurn else { return XCTFail("error") }
        XCTAssertEqual(code2, .limitRate)
        XCTAssertNil(id2)
    }

    func testRejectsUnknownType() {
        XCTAssertThrowsError(try decode("""
        {"v":1,"type":"asr.magic","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":2}
        """)) { error in
            guard case WireError.unknownType = error else { return XCTFail("\(error)") }
        }
    }

    func testRejectsUnknownErrorCode() {
        XCTAssertThrowsError(try decode("""
        {"v":1,"type":"error","turnId":null,"seq":2,"code":"mt.whatever","stage":"mt",
         "message":"x","retryable":true}
        """)) { error in
            guard case WireError.unknownCode = error else { return XCTFail("\(error)") }
        }
    }

    func testRejectsWrongVersionAndMissingFields() {
        XCTAssertThrowsError(try decode("""
        {"v":2,"type":"ready","turnId":"5c3f4b7e-1d2a-4f8b-9c11-2b3d4e5f6a70","seq":1,"direction":"hu-de"}
        """))
        XCTAssertThrowsError(try decode("""
        {"v":1,"type":"asr.final","seq":3}
        """))
    }

    // MARK: fence

    func testFenceDeliversIncreasingSeq() {
        var fence = EventFence()
        let partial = ServerEvent.partial(turnID: turnID, seq: 2, text: "Jó", segmentIndex: 0)
        XCTAssertEqual(fence.accept(partial, activeTurnID: turnID, liveTurnIDs: [turnID]), .deliver)
        let final = ServerEvent.asrFinal(turnID: turnID, seq: 3, text: "Jó napot", sourceLocale: "hu-HU", segmentCount: 1, asrLatencyMs: nil)
        XCTAssertEqual(fence.accept(final, activeTurnID: turnID, liveTurnIDs: [turnID]), .deliver)
        XCTAssertEqual(fence.lastSeq, 3)
    }

    func testFenceDropsDuplicateAndOutOfOrderSeq() {
        var fence = EventFence(lastSeq: 5)
        let stale = ServerEvent.partial(turnID: turnID, seq: 5, text: "x", segmentIndex: 0)
        XCTAssertEqual(
            fence.accept(stale, activeTurnID: turnID, liveTurnIDs: [turnID]),
            .duplicateOrOutOfOrder(lastSeq: 5)
        )
        let behind = ServerEvent.partial(turnID: turnID, seq: 4, text: "x", segmentIndex: 0)
        XCTAssertEqual(
            fence.accept(behind, activeTurnID: turnID, liveTurnIDs: [turnID]),
            .duplicateOrOutOfOrder(lastSeq: 5)
        )
    }

    func testFenceDropsEventsForADeadTurn() {
        var fence = EventFence()
        let late = ServerEvent.mtFinal(turnID: turnID, seq: 9, text: "Guten Tag", engine: "fixture", mtLatencyMs: nil, mtAttempts: nil)
        XCTAssertEqual(fence.accept(late, activeTurnID: nil, liveTurnIDs: []), .staleTurn)
        XCTAssertEqual(fence.lastSeq, 0, "a dropped event must not advance the fence")
    }

    func testFenceAcceptsAnErrorWithoutATurnID() {
        var fence = EventFence()
        let error = ServerEvent.error(code: .limitRate, stage: "limit", turnID: nil, seq: 1, message: "x", retryable: true)
        XCTAssertEqual(fence.accept(error, activeTurnID: nil, liveTurnIDs: []), .deliver)
    }
}
