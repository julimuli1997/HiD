import XCTest
@testable import HidCore

/// The defect measured on `your-phone` on 2026-11-26 20:45:56–58 UTC: every turn started and was
/// cancelled within a second with `reason=route_change`, so no `asr.final` was ever produced.
///
/// Cause: `AVAudioSession.setCategory(_:mode:options:)` and `setActive(true)` — which the app calls
/// on every turn start — post a `routeChangeNotification` themselves. The app mapped **every**
/// route change to `interrupted(.interruption)`, so the turn cancelled the microphone it had just
/// opened.
///
/// The rule lives here, not in the SwiftUI view: `AudioRoutePolicy` decides, the machine obeys.
final class AudioRouteTests: XCTestCase {

    private func cancels(_ effects: [Effect]) -> [CancelReason] {
        effects.compactMap {
            if case .sendCancel(_, let reason) = $0 { return reason }
            return nil
        }
    }

    /// The reason an ignored route change reported, or `nil` when nothing was logged.
    private func ignoredReason(_ effects: [Effect]) -> String? {
        effects.compactMap {
            if case .diagnostic(let event) = $0, event.name == .audioRouteIgnored {
                return event.value(.reason)
            }
            return nil
        }.first
    }

    // MARK: - The reason the app itself produces must be inert

    func testTheAppsOwnSessionConfigurationDoesNotEndTheTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot"))

        let effects = h.send(.audioRouteChanged(.categoryChange))

        XCTAssertEqual(h.state.activeTurnID, id, "the app's own setCategory must not end its turn")
        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .listening)
        XCTAssertEqual(cancels(effects), [], "nothing is cancelled by the app's own configuration")
        XCTAssertEqual(ignoredReason(effects), "categoryChange", "the ignored reason is logged")
    }

    func testARouteReconfigurationDoesNotEndTheTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.b)

        let effects = h.send(.audioRouteChanged(.routeConfigurationChange))

        XCTAssertEqual(h.state.activeTurnID, id)
        XCTAssertEqual(cancels(effects), [])
        XCTAssertEqual(ignoredReason(effects), "routeConfigurationChange")
    }

    func testNewDeviceAvailableDoesNotEndTheTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.a)

        let effects = h.send(.audioRouteChanged(.newDeviceAvailable))

        XCTAssertEqual(h.state.activeTurnID, id, "plugging in headphones must not kill the turn")
        XCTAssertEqual(cancels(effects), [])
        XCTAssertEqual(ignoredReason(effects), "newDeviceAvailable")
    }

    // MARK: - A genuinely lost input route still ends the turn (unchanged behaviour)

    func testALostInputRouteEndsTheTurnWithRouteChange() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Guten Tag"))

        let effects = h.send(.audioRouteChanged(.oldDeviceUnavailable))

        let turn = try XCTUnwrap(h.state.turn(id))
        XCTAssertEqual(turn.phase, .incomplete)
        XCTAssertEqual(turn.footer, .cardTurnEndedInterruption)
        XCTAssertEqual(cancels(effects), [.route_change])
        XCTAssertNil(h.state.activeTurnID)
    }

    func testNoSuitableRouteEndsTheTurn() throws {
        let h = Harness()
        let id = try h.startTurn(.b)

        let effects = h.send(.audioRouteChanged(.noSuitableRouteForCategory))

        XCTAssertEqual(try XCTUnwrap(h.state.turn(id)).phase, .incomplete)
        XCTAssertEqual(cancels(effects), [.route_change])
    }

    // MARK: - The policy table, so a future reason cannot default to "interrupt"

    func testPolicyTable() {
        let interrupts: [AudioRouteReason] = [.oldDeviceUnavailable, .noSuitableRouteForCategory]
        let inert: [AudioRouteReason] = [
            .unknown, .newDeviceAvailable, .categoryChange, .override, .wakeFromSleep,
            .routeConfigurationChange
        ]

        for reason in AudioRouteReason.allCases {
            XCTAssertEqual(
                AudioRoutePolicy.interruptsTurn(reason),
                interrupts.contains(reason),
                "\(reason) has no entry in the policy table"
            )
        }
        XCTAssertEqual(interrupts.count + inert.count, AudioRouteReason.allCases.count)
    }
}