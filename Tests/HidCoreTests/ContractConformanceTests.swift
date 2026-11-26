import XCTest
@testable import HidCore

/// The Swift side of speech-v1 must equal the broker's own contract files. These tests
/// read `contracts/*.json` from the repository and fail on drift in either direction, so a
/// code or limit can never exist on one side only.
final class ContractConformanceTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // HidCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repo root

    private func loadJSON(_ relative: String) throws -> [String: Any] {
        let url = Self.repoRoot.appendingPathComponent(relative)
        let data = try Data(contentsOf: url)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any],
                             "\(relative) is not a JSON object")
    }

    // MARK: error registry drift

    func testEveryRegistryCodeExistsInSwiftAndViceVersa() throws {
        let errors = try loadJSON("contracts/speech-v1.errors.json")
        let codes = try XCTUnwrap(errors["codes"] as? [String: Any])

        let upstream = Set(codes.keys)
        let local = Set(ErrorCode.allCases.map(\.rawValue))

        XCTAssertEqual(local.subtracting(upstream), [], "Swift has codes the contract does not")
        XCTAssertEqual(upstream.subtracting(local), [], "the contract has codes Swift does not")
    }

    func testEveryRegistryAttributeMatches() throws {
        let errors = try loadJSON("contracts/speech-v1.errors.json")
        let codes = try XCTUnwrap(errors["codes"] as? [String: Any])

        for code in ErrorCode.allCases {
            let row = try XCTUnwrap(codes[code.rawValue] as? [String: Any], "\(code.rawValue) missing upstream")
            let entry = ErrorRegistry.entry(for: code)
            XCTAssertEqual(entry.stage, row["stage"] as? String, "\(code.rawValue) stage")
            XCTAssertEqual(entry.http, row["http"] as? Int, "\(code.rawValue) http")
            XCTAssertEqual(entry.wsClose, row["wsClose"] as? Int, "\(code.rawValue) wsClose")
            XCTAssertEqual(entry.retryable, row["retryable"] as? Bool, "\(code.rawValue) retryable")
            XCTAssertEqual(entry.message, row["message"] as? String, "\(code.rawValue) message")
        }
    }

    /// The transport limits in the schema are the constants the client actually uses.
    func testTransportLimitsMatchTheWireContract() throws {
        let events = try loadJSON("contracts/speech-v1.events.json")
        let transport = try XCTUnwrap(events["transport"] as? [String: Any])
        let limits = try XCTUnwrap(transport["limits"] as? [String: Any])

        XCTAssertEqual(WireLimits.activeTurns, limits["activeTurns"] as? Int)
        XCTAssertEqual(WireLimits.frameBytes, limits["frameBytes"] as? Int)
        XCTAssertEqual(WireLimits.sampleRateHz, limits["sampleRateHz"] as? Int)
        XCTAssertEqual(WireLimits.channels, limits["channels"] as? Int)
        XCTAssertEqual(WireLimits.pcmCapBytes, limits["pcmCapBytes"] as? Int)
        XCTAssertEqual(WireLimits.pcmCapSeconds, limits["pcmCapSeconds"] as? Int)
        XCTAssertEqual(WireLimits.asrFinalDeadlineMs, limits["asrFinalDeadlineMs"] as? Int)
        XCTAssertEqual(WireLimits.startDeadlineMs, limits["startDeadlineMs"] as? Int)
        XCTAssertEqual(WireLimits.mtDeadlineMs, limits["mtDeadlineMs"] as? Int)
        XCTAssertEqual(WireLimits.ttsFirstFrameDeadlineMs, limits["ttsFirstFrameDeadlineMs"] as? Int)
        XCTAssertEqual(WireLimits.clientNoSpeechTimeoutMs, limits["clientNoSpeechTimeoutMs"] as? Int)
        XCTAssertEqual(WireLimits.clientTransportQueueMs, limits["clientTransportQueueMs"] as? Int)

        // …and the client's own components agree with those limits.
        let gate = VADGate()
        XCTAssertEqual(gate.config.frameBytes, WireLimits.frameBytes)
        XCTAssertEqual(gate.config.sampleRateHz, WireLimits.sampleRateHz)
        XCTAssertEqual(gate.config.pcmCapBytes, WireLimits.pcmCapBytes)
        XCTAssertEqual(gate.config.noSpeechTimeoutMS, WireLimits.clientNoSpeechTimeoutMs)
        XCTAssertEqual(Timings().noSpeechTimeoutMS, WireLimits.clientNoSpeechTimeoutMs)
    }

    func testWireEnumsMatchTheSchema() throws {
        let events = try loadJSON("contracts/speech-v1.events.json")
        let defs = try XCTUnwrap(events["$defs"] as? [String: Any])

        let directions = try XCTUnwrap((defs["direction"] as? [String: Any])?["enum"] as? [String])
        XCTAssertEqual(WireDirection.allCases.map(\.rawValue).sorted(), directions.sorted())

        let endReasons = try XCTUnwrap(
            ((defs["clientEnd"] as? [String: Any])?["properties"] as? [String: Any])?["reason"] as? [String: Any]
        )
        XCTAssertEqual(WireEndReason.allCases.map(\.rawValue).sorted(), (endReasons["enum"] as? [String] ?? []).sorted())

        let cancelReasons = try XCTUnwrap(
            ((defs["clientCancel"] as? [String: Any])?["properties"] as? [String: Any])?["reason"] as? [String: Any]
        )
        XCTAssertEqual(WireCancelReason.allCases.map(\.rawValue).sorted(), (cancelReasons["enum"] as? [String] ?? []).sorted())

        // Every **server** `type` const in the schema is a known event type (client control
        // message names are asserted by `WireCodecTests` against the same schema).
        var upstreamTypes: [String] = []
        for (name, value) in defs where name.hasPrefix("server") {
            guard let definition = value as? [String: Any],
                  let properties = definition["properties"] as? [String: Any],
                  let type = properties["type"] as? [String: Any],
                  let const = type["const"] as? String
            else { continue }
            upstreamTypes.append(const)
        }
        XCTAssertEqual(WireEventType.allCases.map(\.rawValue).sorted(), upstreamTypes.sorted())
    }

    /// Each direction has exactly one wire code and the app's `Direction` covers both.
    func testDirectionCoversEveryWireValue() {
        XCTAssertEqual(
            Set([Direction(speaker: .a).wireCode, Direction(speaker: .b).wireCode]),
            Set(WireDirection.allCases.map(\.rawValue))
        )
    }

    // MARK: recovery mapping (ADR §7)

    func testEveryCodeHasARecoveryAndNoneIsUndefined() {
        for code in ErrorCode.allCases {
            // Exhaustive by construction: `recovery(for:)` has no `default` clause, so a new
            // code fails to compile until its client action is decided.
            _ = RecoveryMap.recovery(for: code)
        }
        XCTAssertEqual(ErrorCode.allCases.count, 48, "the closed registry has 48 codes")
    }

    func testRecoveryAssignmentsFollowTheADRFailureTable() {
        // ADR §7 rows that the app must not get wrong.
        XCTAssertEqual(RecoveryMap.recovery(for: .asrNoSpeech), .noSpeech)
        XCTAssertEqual(RecoveryMap.recovery(for: .asrTimeout), .localDecode)
        XCTAssertEqual(RecoveryMap.recovery(for: .asrProviderUnavailable), .localDecode)
        XCTAssertEqual(RecoveryMap.recovery(for: .asrBadAudio), .rejectUtterance)
        XCTAssertEqual(RecoveryMap.recovery(for: .mtTimeout), .failTurn(.timeout))
        XCTAssertEqual(RecoveryMap.recovery(for: .mtProviderUnavailable), .failTurn(.serviceUnavailable))
        XCTAssertEqual(RecoveryMap.recovery(for: .mtTransientRetryExhausted), .failTurn(.serviceUnavailable))
        XCTAssertEqual(RecoveryMap.recovery(for: .mtUnauthorized), .localModeForSession)
        XCTAssertEqual(RecoveryMap.recovery(for: .mtUnsupportedPair), .pairUnavailable)
        XCTAssertEqual(RecoveryMap.recovery(for: .ttsFirstFrameTimeout), .audioUnavailable)
        XCTAssertEqual(RecoveryMap.recovery(for: .ttsVoiceUnavailable), .audioUnavailable)
        XCTAssertEqual(RecoveryMap.recovery(for: .limitRate), .backoff(retryAfterSeconds: nil))
        XCTAssertEqual(RecoveryMap.recovery(for: .authTokenExpired), .localModeForSession)
        XCTAssertEqual(RecoveryMap.recovery(for: .authUnauthorized), .localModeForSession)
        XCTAssertEqual(RecoveryMap.recovery(for: .authAttestUnavailable), .localModeForSession)
        XCTAssertEqual(RecoveryMap.recovery(for: .cloudNotConfigured), .localModeForSession)
        XCTAssertEqual(RecoveryMap.recovery(for: .pcmBadFrame), .clientBug)
        XCTAssertEqual(RecoveryMap.recovery(for: .wsProtocolViolation), .clientBug)
        XCTAssertEqual(RecoveryMap.recovery(for: .internalError), .internalFallback)
    }

    /// G1/G2 from the contract QC: the app must never wait for a close frame it may not get.
    func testRateLimitDoesNotWaitForACloseFrame() {
        XCTAssertEqual(ErrorRegistry.entry(for: .limitRate).wsClose, 4429)
        guard case .backoff = RecoveryMap.recovery(for: .limitRate) else {
            return XCTFail("limit.rate must back off, not wait for a 4429 close")
        }
    }

    /// The contract authority for this deployment is the broker's own copy: the free local
    /// stack is what runs, so `providerMode: local`, the [1500, 3000] ASR deadline enum and
    /// the 3000 ms local deadline must survive every re-vendor of `contracts/`.
    func testLocalProviderDeploymentIsTheContractAuthority() throws {
        let events = try loadJSON("contracts/speech-v1.events.json")
        let transport = try XCTUnwrap(events["transport"] as? [String: Any])
        let limits = try XCTUnwrap(transport["limits"] as? [String: Any])
        XCTAssertEqual(limits["asrFinalDeadlineMsLocal"] as? Int, 3000)
        XCTAssertEqual(WireLimits.asrFinalDeadlineMsLocal, 3000)
        XCTAssertEqual(WireLimits.asrFinalDeadlineMs, 1500)

        let defs = try XCTUnwrap(events["$defs"] as? [String: Any])
        let ready = try XCTUnwrap(defs["serverReady"] as? [String: Any])
        let properties = try XCTUnwrap(ready["properties"] as? [String: Any])
        let deadline = try XCTUnwrap(properties["asrFinalDeadlineMs"] as? [String: Any])
        XCTAssertEqual(deadline["enum"] as? [Int], [1500, 3000])
        let mode = try XCTUnwrap(properties["providerMode"] as? [String: Any])
        XCTAssertEqual(mode["enum"] as? [String], ["cloud", "fixture", "local"])
    }
}
