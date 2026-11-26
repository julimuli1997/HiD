import XCTest
@testable import HidCore

/// Process death, modelled honestly: a **brand-new** `AppState` — exactly what `AppModel.init`
/// builds at launch — plus a brand-new handle over the **same durable bytes**. Nothing is carried
/// over in memory, so a test that passes here proves the *store* carries the preference, not the
/// object graph.
///
/// The owner's report was "Settings disappear on close/reopen". The shipped app has no durable
/// store at all: `HidApp` builds a fresh `AppModel`, `AppModel.init` builds a fresh `AppState`, and
/// `start()` only re-reads the microphone, the Keychain item and the (unbuilt) local capability.
/// `autoplay` — the one ordinary preference on `SET-1` — therefore cannot survive.
final class SettingsPersistenceTests: XCTestCase {

    /// The device's durable bytes. `failNextWrite` models a full disk or a protected-data error;
    /// a failed write must leave `bytes` exactly as it was (`C5`).
    private final class DeviceStore: DurableSettingsStore, @unchecked Sendable {
        var bytes: Data?
        private(set) var writes = 0
        var failNextWrite = false

        func load() -> Data? { bytes }

        func save(_ data: Data) throws {
            if failNextWrite { throw DurableSettingsStoreError.unavailable(-34_018) }
            writes += 1
            bytes = data
        }

        func clear() throws { bytes = nil }
    }

    /// One launch of the app: fresh state, then the durable read `AppModel.start()` performs.
    private func relaunched(_ store: DeviceStore) -> AppState {
        var state = AppState()
        SettingsPersistence.restore(into: &state, from: store)
        return state
    }

    // MARK: - 1. the reported bug: an ordinary preference is gone after close/reopen

    func testTheAutoplayPreferenceSurvivesProcessDeath() {
        let device = DeviceStore()

        // first process: the owner flips the one switch on `SET-1`
        var first = AppState()
        XCTAssertFalse(first.autoplay, "D5 / base §10: autoplay is off by default")
        first.autoplay = true
        XCTAssertTrue(SettingsPersistence.persist(first, to: device))

        // second process: nothing in memory, the same durable bytes
        XCTAssertTrue(relaunched(device).autoplay,
                      "an ordinary preference must survive process death")
    }

    func testTheReducerAsksForThePreferenceToBeMadeDurable() {
        var state = AppState()
        let effects = ConversationMachine().reduce(&state, .setAutoplay(true))
        XCTAssertTrue(effects.contains(.persistSettings),
                      "the reducer must emit the request; the app layer performs the write")
        XCTAssertTrue(state.autoplay, "the in-memory switch still follows the tap immediately")
    }

    func testOnlyThePersistedPreferenceIsRestoredAndTheRestOfTheStateIsAFreshDefault() {
        let device = DeviceStore()
        var first = AppState()
        first.autoplay = true
        _ = SettingsPersistence.persist(first, to: device)

        let second = relaunched(device)
        XCTAssertTrue(second.autoplay)
        XCTAssertTrue(second.turns.isEmpty, "no conversation is restored")
        XCTAssertEqual(second.consent, .notAsked, "upload consent is session-local")
        XCTAssertEqual(second.brokerConfig, .notSetUp, "the broker comes from the Keychain, not here")
        XCTAssertNil(second.activeTurnID, "no recording is ever resumed")
        XCTAssertEqual(second.playback, .idle)
    }

    // MARK: - 2. negative privacy: the file may hold ordinary preferences and nothing else

    func testThePersistedPayloadCarriesNoConversationContentAndNoConsent() throws {
        let h = Harness()
        h.state.autoplay = true
        _ = try h.completeTurn(.a, source: "Szia, hogy vagy?", target: "Hallo, wie geht es dir?")
        h.state.consent = .granted
        h.state.brokerConfig = .saved

        let data = SettingsPersistence.encode(SettingsPersistence.capture(h.state))
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any],
            "the durable settings must be one plain JSON object"
        )
        XCTAssertEqual(Set(object.keys), DurableSettings.allowedKeys,
                       "the key set is closed: adding a field is a deliberate act")
        XCTAssertEqual(DurableSettings.allowedKeys, ["autoplay", "version"])

        let text = String(decoding: data, as: UTF8.self)
        for forbidden in ["Szia", "Hallo", "consent", "token", "broker", "transcript", "http"] {
            XCTAssertFalse(text.localizedCaseInsensitiveContains(forbidden),
                           "the settings file must never carry “\(forbidden)”")
        }
    }

    func testATamperedOrForeignPayloadCannotRestoreConsentOrContent() {
        let device = DeviceStore()
        device.bytes = Data("""
        {"version":1,"autoplay":true,"consent":"granted","broker":"reachable",
         "turns":[{"text":"Szia"}],"cloudUploadConsent":true,"token":"abc123"}
        """.utf8)

        let state = relaunched(device)
        XCTAssertTrue(state.autoplay, "the ordinary preference is honoured")
        XCTAssertEqual(state.consent, .notAsked,
                       "session-local upload consent is never durable — a file cannot grant it")
        XCTAssertTrue(state.turns.isEmpty, "no transcript is ever restored")
        XCTAssertEqual(state.brokerConfig, .notSetUp,
                       "config comes from the one Keychain item, never from a settings file")
    }

    func testUnreadableBytesChangeNothing() {
        let device = DeviceStore()
        device.bytes = Data([0x00, 0xff, 0x7b, 0x22])   // not JSON
        var state = AppState()
        state.autoplay = true
        let outcome = SettingsPersistence.restore(into: &state, from: device)
        XCTAssertEqual(outcome, .corrupt)
        XCTAssertTrue(state.autoplay, "a corrupt file invents nothing and destroys nothing")
    }

    func testAnEmptyStoreIsReportedAsAbsentAndLeavesTheDefaults() {
        let device = DeviceStore()
        var state = AppState()
        let outcome = SettingsPersistence.restore(into: &state, from: device)
        XCTAssertEqual(outcome, .absent)
        XCTAssertFalse(state.autoplay)
    }

    // MARK: - 3. `C5`: a failed write leaves the previous preference byte-identical

    func testAFailedWriteKeepsThePreviousPreference() {
        let device = DeviceStore()
        var state = AppState()
        XCTAssertTrue(SettingsPersistence.persist(state, to: device))   // autoplay = false
        let before = device.bytes

        device.failNextWrite = true
        state.autoplay = true
        XCTAssertFalse(SettingsPersistence.persist(state, to: device), "the write failed")
        XCTAssertEqual(device.bytes, before, "C5: the previous item is untouched, not half-written")
        XCTAssertFalse(relaunched(device).autoplay, "and the previous preference still wins")
    }

    // MARK: - 4. a restored autoplay must not autoplay, capture or send anything

    func testRestoredAutoplayStartsNothingAtLaunch() {
        let device = DeviceStore()
        var first = AppState()
        first.autoplay = true
        _ = SettingsPersistence.persist(first, to: device)

        let restored = relaunched(device)
        XCTAssertTrue(restored.autoplay)

        // The first frames of the relaunched app: a foreground transition, then two seconds of ticks.
        let h = Harness()
        h.state = restored
        h.send(.foregrounded)
        for _ in 0..<20 { h.advance(100) }

        XCTAssertTrue(h.state.turns.isEmpty)
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertNil(h.state.pendingSpeaker)
        XCTAssertEqual(h.state.consent, .notAsked)
        XCTAssertFalse(h.effects.contains { $0.isCapture }, "autoplay must never open the microphone")
        XCTAssertFalse(h.effects.contains { $0.isNetworkEgress }, "autoplay must never send a byte")
        XCTAssertFalse(h.effects.contains { $0.isPrepareSpeech || $0.isStartPlayback },
                       "there is nothing to play at launch")
    }
}

private extension Effect {
    var isCapture: Bool {
        if case .openCapture = self { return true }
        return false
    }

    var isNetworkEgress: Bool {
        switch self {
        case .sendStart, .sendEnd, .sendCancel, .requestTranslation:
            return true
        default:
            return false
        }
    }

    var isStartPlayback: Bool {
        if case .startPlayback = self { return true }
        return false
    }
}
