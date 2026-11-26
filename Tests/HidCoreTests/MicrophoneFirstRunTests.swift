import XCTest
@testable import HidCore

/// First-run microphone permission: the reachable path, and the dead end it replaced.
///
/// The owner's device report (1.1 (3)): the in-app microphone action opened the app's *iOS
/// Settings* page, which showed no Microphone row at all — because the app had never asked, so
/// iOS had nothing to list. `SettingsView` routed every non-`granted` state to
/// `UIApplication.openSettingsURLString`, and base §10's "opens iOS Settings when the status is
/// Off" was written for a permission iOS already knows about.
///
/// These tests pin the replacement policy where it is cheapest and most honestly assertable: on
/// the pure model. They prove the *decisions* — which tap does what, and that a grant neither
/// records nor sends — not the rendering. The view's use of the policy is covered by
/// `tools/check_app_static.py` and by the compile on macOS.
final class MicrophoneFirstRunTests: XCTestCase {

    // MARK: - The row policy (§10 SET-1, delta §4.1/§4.3)

    /// The bug: `undetermined` is not "Off", it is "never asked". iOS Settings cannot grant it —
    /// the toggle does not exist until the app has raised the system prompt once — so the row must
    /// go to the app's own `P1` rationale, which is the only surface that can lead to the prompt.
    func testUnrequestedPermissionRoutesToTheRationaleNotToIOSSettings() {
        XCTAssertEqual(MicrophoneRowPolicy.action(for: .undetermined), .requestPermission,
                       "a never-requested permission has no toggle in iOS Settings; the row must "
                       + "reach P1, whose Continue raises the system prompt")
        XCTAssertNotEqual(MicrophoneRowPolicy.action(for: .undetermined), .openSystemSettings)
    }

    /// `denied` is the one state where iOS Settings *is* the right destination: the toggle exists
    /// there, and the app must not re-prompt (iOS will not show it twice anyway, base §7.4).
    func testDeniedPermissionRoutesToIOSSettings() {
        XCTAssertEqual(MicrophoneRowPolicy.action(for: .denied), .openSystemSettings)
    }

    /// `granted` is a status, never an action: no prompt, no Settings hop that would suggest
    /// something is wrong, and never a second request.
    func testGrantedPermissionIsAStatusRowAndNeverRePrompts() {
        XCTAssertEqual(MicrophoneRowPolicy.action(for: .granted), .statusOnly)
        XCTAssertNotEqual(MicrophoneRowPolicy.action(for: .granted), .requestPermission)
        XCTAssertNotEqual(MicrophoneRowPolicy.action(for: .granted), .openSystemSettings)
    }

    /// `restricted` (Screen Time / MDM) cannot be granted by the user or by iOS Settings. It gets
    /// an explanation and nothing else: no prompt, no Settings hop that cannot help.
    func testRestrictedPermissionIsExplainedWithoutSettingsOrPrompt() {
        XCTAssertEqual(MicrophoneRowPolicy.action(for: .restricted), .explainRestriction)
        XCTAssertNotEqual(MicrophoneRowPolicy.action(for: .restricted), .requestPermission)
        XCTAssertNotEqual(MicrophoneRowPolicy.action(for: .restricted), .openSystemSettings)
    }

    /// Every state has exactly one action — the row is never a dead control and never falls
    /// through to "do nothing visible".
    func testEveryPermissionStateHasExactlyOneRowAction() {
        XCTAssertEqual(Set(MicrophoneRowAction.allCases).count, 4)
        for mic in [MicPermission.undetermined, .denied, .granted, .restricted] {
            XCTAssertNotNil(MicrophoneRowPolicy.action(for: mic), "no action for \(mic)")
        }
    }

    // MARK: - The reachable first-run flow, before any backend/provider config

    /// delta §1.3 step 3 precedes step 4: on a fresh install the first talk tap must present `P1`,
    /// not answer "service not configured". A grant is not a capture (§1.3 property 2).
    func testFirstRunTapPresentsTheRationaleBeforeTheConfigGate() {
        let h = firstRunHarness()

        let effects = h.send(.tapTalk(.a))

        XCTAssertEqual(effects, [.presentRationale])
        XCTAssertEqual(h.state.pendingSpeaker, .a)
        XCTAssertTrue(h.state.turns.isEmpty, "nothing captured on the rationale tap")
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertEqual(h.state.consent, .notAsked, "the rationale is not a consent surface")
    }

    /// `Allow` re-enters the chain at step 4 — and step 4 is closed, so nothing is captured and
    /// the config banner stands. The grant is not a turn and not a consent (§3.8).
    func testAllowingAfterTheRationaleWithNoConfigCapturesNothingAndIsNotConsent() {
        let h = firstRunHarness()
        h.send(.tapTalk(.a))
        XCTAssertEqual(h.state.pendingSpeaker, .a)

        let effects = h.send(.micPermissionChanged(.granted))

        XCTAssertFalse(effects.contains { $0.isCaptureOrSend }, "a grant must not record or send")
        XCTAssertTrue(h.state.turns.isEmpty)
        XCTAssertEqual(h.state.mic, .granted)
        XCTAssertEqual(h.state.brokerConfig, .notSetUp, "a grant never configures the service")
        XCTAssertEqual(h.state.consent, .notAsked, "a grant never grants cloud consent")
        XCTAssertFalse(h.state.egressAllowed, "nothing may leave the device")
        XCTAssertEqual(h.state.conversationBanner, .configMissing)
    }

    /// The grant that arrives from the Settings row has no pending speaker at all: it must be a
    /// pure axis update. This is the regression guard for "permission grant must not
    /// automatically record/send or imply cloud consent".
    func testAGrantFromTheSettingsRowStartsNothingAtAll() {
        let h = firstRunHarness()
        XCTAssertNil(h.state.pendingSpeaker)

        let effects = h.send(.micPermissionChanged(.granted))

        XCTAssertFalse(effects.contains { $0.isCaptureOrSend })
        XCTAssertTrue(h.state.turns.isEmpty, "no turn, no capture card, no socket")
        XCTAssertNil(h.state.activeTurnID)
        XCTAssertEqual(h.state.consent, .notAsked)
        XCTAssertEqual(h.state.brokerConfig, .notSetUp)
        XCTAssertFalse(h.state.egressAllowed)
        XCTAssertTrue(effects.contains { if case .diagnostic = $0 { return true } else { return false } },
                      "the permission change is still recorded as a content-free diagnostic")
    }

    /// `Not now` on `P1` — reachable from the row too — changes nothing but the announcement
    /// (delta §4.4): `mic` stays `undetermined`, so the row keeps offering the rationale.
    func testRationaleDismissedFromTheRowChangesNothingButAnnouncesOnce() {
        let h = firstRunHarness()

        let effects = h.send(.rationaleDismissed)

        XCTAssertEqual(h.state.mic, .undetermined)
        XCTAssertEqual(h.state.consent, .notAsked)
        XCTAssertEqual(h.state.brokerConfig, .notSetUp)
        XCTAssertNil(h.state.pendingSpeaker)
        let announcements = effects.compactMap { effect -> String? in
            if case .announce(let text) = effect { return text }
            return nil
        }
        XCTAssertEqual(announcements, [CopyDeck.resolve(.a11yAnnounceMicRationaleDismissed).text])
        XCTAssertEqual(MicrophoneRowPolicy.action(for: h.state.mic), .requestPermission,
                       "the row still offers P1 after a dismissal")
    }

    /// The inspected gating, recorded as a test so it cannot drift silently: while the service is
    /// unconfigured the dock is disabled by `B01` (rank 3, delta §1.5), so **no** talk tap can
    /// reach the chain at all. The Settings row is therefore the first-run route — which is why
    /// routing it to iOS Settings was a dead end rather than a slow path.
    func testTheConfigBannerDisablesTheDockSoTheSettingsRowIsTheFirstRunRoute() {
        let h = firstRunHarness()

        XCTAssertEqual(h.state.conversationBanner, .configMissing)
        XCTAssertEqual(h.state.dockMode, .disabled)
        XCTAssertEqual(h.state.dockCaption().fragments, [.notSetUp])
        XCTAssertEqual(MicrophoneRowPolicy.action(for: h.state.mic), .requestPermission)
    }

    // MARK: - "explained safely" needs no new copy

    /// The restricted explanation reuses the approved rank-2 surface: `E1-mic-restricted` has no
    /// action row (base §7.3), and both the English rows and the paired block exist in the deck.
    /// Nothing new is invented for the Settings row.
    func testRestrictedExplanationUsesOnlyApprovedDeckRows() {
        XCTAssertNil(ConversationBanner.micRestricted.actionKey,
                     "iOS Settings cannot grant a device policy — no action row")
        XCTAssertNil(ConversationBanner.micRestricted.secondaryActionKey)
        XCTAssertEqual(ConversationBanner.micRestricted.pairedSet, .micRestricted)

        XCTAssertFalse(CopyDeck.resolve(.bannerMicRestrictedTitle).text.isEmpty)
        XCTAssertFalse(CopyDeck.resolve(.bannerMicRestrictedBody).text.isEmpty)
        XCTAssertFalse(CopyDeck.resolve(.micRestricted, language: .hungarian).text.isEmpty)
        XCTAssertFalse(CopyDeck.resolve(.micRestricted, language: .german).text.isEmpty)
    }

    // MARK: - helpers

    /// A fresh install: nothing configured, nothing asked, nothing granted.
    private func firstRunHarness() -> Harness {
        let h = Harness()
        h.state.mic = .undetermined
        h.state.brokerConfig = .notSetUp
        h.state.consent = .notAsked
        h.state.broker = .unknown
        h.state.network = .online
        h.state.pair = .available
        return h
    }
}

private extension Effect {
    /// Anything that would touch the microphone or the broker socket.
    var isCaptureOrSend: Bool {
        switch self {
        case .openCapture, .sendStart, .sendEnd, .sendCancel, .requestTranslation:
            true
        default:
            false
        }
    }
}
