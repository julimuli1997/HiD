import XCTest
@testable import HidCore

/// The front page's one button. On a fresh install the dock is disabled by `B01`
/// (`Translation service not set up`) and the only way into `SET-1` is that banner's
/// `Open Settings`. The owner reported that tapping it does nothing.
///
/// The shipped dispatch lives in the SwiftUI layer (`DockView.BannerView.perform`), which no
/// `swift test` can reach: it switched on `CopyKey` and handled only `action.openSettings`,
/// `action.settings`, `action.checkAgain`, `action.tryAgain`, `action.reviewConsent` and
/// `action.notNow`, with a silent `default: break`. `B01`/`B02`/`B05c` ship
/// `action.openAppSettings` — a key that fell into that default. This file pins the
/// **destination** of every key a banner can show, so the app layer has nothing left to decide.
final class BannerDispatchTests: XCTestCase {

    // MARK: - 1. the reported bug

    func testTheFrontPageOpenSettingsButtonHasADestination() {
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionOpenAppSettings),
                       .openAppSettings,
                       "B01/B02/B05c's button is the one the owner reported as dead")
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .configMissing), .openAppSettings)
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .credentialRejected), .openAppSettings)
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .serviceUnavailable), .openAppSettings)
    }

    // MARK: - 2. every action a banner can show is routed

    func testEveryActionAnyBannerCanShowHasAnIntent() {
        for banner in ConversationBanner.allCases {
            if let primary = banner.actionKey {
                XCTAssertNotEqual(
                    BannerActionDispatch.intent(forBanner: banner, actionKey: primary), .none,
                    "\(banner): primary action “\(primary.rawValue)” has no destination"
                )
            }
            if let secondary = banner.secondaryActionKey {
                XCTAssertNotEqual(
                    BannerActionDispatch.intent(forBanner: banner, actionKey: secondary), .none,
                    "\(banner): secondary action “\(secondary.rawValue)” has no destination"
                )
            }
            // The primary mapping and the banner-level one must agree, or the app would route the
            // same button two ways depending on which entry point it used.
            XCTAssertEqual(BannerActionDispatch.intent(forBanner: banner),
                           banner.actionKey.map {
                               BannerActionDispatch.intent(forBanner: banner, actionKey: $0)
                           } ?? .none)
        }
    }

    func testEveryDeckActionKeyThatIsNotASheetButtonIsRouted() {
        // `action.continue` belongs to the rationale and consent sheets, which are buttons of their
        // own and never pass through the banner slot. Every other deck action key is a banner
        // action, so it must have a destination.
        let sheetOnly: Set<CopyKey> = [.actionContinue]
        let actionKeys = CopyKey.allCases.filter {
            $0.rawValue.hasPrefix("action.") && !sheetOnly.contains($0)
        }
        XCTAssertFalse(actionKeys.isEmpty, "the deck has banner action keys")
        for key in actionKeys {
            XCTAssertNotEqual(BannerActionDispatch.intent(forActionKey: key), .none,
                              "“\(key.rawValue)” is a deck action key with no destination")
        }
    }

    /// The exact set of keys the banner slot can hand to the app. A new banner action key makes
    /// this fail rather than silently doing nothing on a phone.
    func testTheBannerActionVocabularyIsClosed() {
        var keys = Set<CopyKey>()
        for banner in ConversationBanner.allCases {
            if let primary = banner.actionKey { keys.insert(primary) }
            if let secondary = banner.secondaryActionKey { keys.insert(secondary) }
        }
        XCTAssertEqual(keys, [.actionOpenAppSettings, .actionOpenSettings, .actionSettings,
                              .actionCheckAgain, .actionTryAgain, .actionReviewConsent,
                              .actionNotNow])
    }

    func testTheBannersThatRenderNoActionRouteNowhere() {
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .micRestricted), .none,
                       "base §7.3: the restricted variant carries no action row")
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .micGranted), .none)
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .consentRevoked), .reviewConsent,
                       "B04b's one action is Review")
    }

    // MARK: - 3. the two Settings doors are different doors

    func testOpenIOSSettingsOpensIOSSettingsAndOpenSettingsOpensTheApp() {
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionOpenSettings),
                       .openIOSSettings,
                       "“Open iOS Settings” must reach the iOS Settings app, not SET-1")
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionSettings),
                       .openAppSettings,
                       "pairUnavailable's secondary “Settings” is the in-app screen")
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .micDenied), .openIOSSettings)
        XCTAssertNotEqual(CopyDeck.resolve(.actionOpenSettings).text,
                          CopyDeck.resolve(.actionOpenAppSettings).text,
                          "two different destinations must not read the same")
    }

    // MARK: - 4. the other banner actions keep their meaning

    func testTheOtherBannerActionsKeepTheirMeaning() {
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionCheckAgain), .checkPairAgain)
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionNotNow), .dismissRationale)
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionReviewConsent), .reviewConsent)

        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .pairUnavailable), .checkPairAgain)
        XCTAssertEqual(BannerActionDispatch.secondaryIntent(forBanner: .pairUnavailable),
                       .openAppSettings)
        XCTAssertEqual(BannerActionDispatch.secondaryIntent(forBanner: .micDenied), .dismissRationale)

        // `Try again` means two different things and the banner decides which: `B05a` re-reads the
        // path monitor, `B05b` makes one TCP+TLS attempt.
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .offline), .recheckReachability)
        XCTAssertEqual(BannerActionDispatch.intent(forBanner: .brokerUnreachable), .retryTransport)
        XCTAssertEqual(BannerActionDispatch.intent(forActionKey: .actionTryAgain), .retryTransport)
    }

    func testTheIntentVocabularyIsClosed() {
        // Seven destinations, one no-op. A new case is a deliberate act and breaks this test.
        XCTAssertEqual(Set(BannerIntent.allCases.map(\.rawValue)),
                       ["openAppSettings", "openIOSSettings", "checkPairAgain", "retryTransport",
                        "recheckReachability", "reviewConsent", "dismissRationale", "none"])
    }
}
