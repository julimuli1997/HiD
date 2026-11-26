import Foundation

/// What a banner action *means*, separated from which function implements it.
///
/// The deck decides the words ("Open Settings" vs "Open iOS Settings"); this enum decides the
/// destination. The app layer switches on this exhaustively, so a key cannot fall into a silent
/// `default` again.
///
/// The distinction that was shipped wrong: `B01`/`B02`/`B05c` say **Open Settings** and must reach
/// `SET-1` inside the app, while `E1-mic-denied` says **Open iOS Settings** and must reach the
/// app's page in the iOS Settings app. They are two different doors and they read differently.
public enum BannerIntent: String, Sendable, Equatable, CaseIterable {
    /// `SET-1` in-app, scrolled to the row the banner is about.
    case openAppSettings
    /// The app's own page in the iOS Settings app.
    case openIOSSettings
    /// `B05c`/`F5` pair re-read: the pair **signal**, never a failed recognition.
    case checkPairAgain
    /// `B05b`: one TCP + TLS attempt, no application bytes.
    case retryTransport
    /// `B05a`: re-read the path monitor.
    case recheckReachability
    /// Open the consent sheet (`B04a`/`B04b`).
    case reviewConsent
    /// `E1-mic-denied`'s `Not now`.
    case dismissRationale
    /// Not an action. Never returned for a key a banner can show — `BannerDispatchTests` asserts it.
    case none
}

/// The one mapping from a deck action key (and the banner that showed it) to its destination.
///
/// It lives in `HidCore` rather than in the SwiftUI layer for one reason: the shipped
/// `BannerView.perform` was untestable, and the bug the owner reported was inside it. The app layer
/// now only *executes*: `switch BannerActionDispatch.intent(forBanner:actionKey:)` with no default.
public enum BannerActionDispatch {

    /// The destination a deck action key names. `.none` for a key that is not an action.
    public static func intent(forActionKey key: CopyKey) -> BannerIntent {
        switch key {
        // Two Settings doors, and only these two spellings.
        case .actionOpenAppSettings, .actionSettings: return .openAppSettings
        case .actionOpenSettings: return .openIOSSettings
        case .actionCheckAgain: return .checkPairAgain
        case .actionTryAgain: return .retryTransport
        case .actionReviewConsent: return .reviewConsent
        case .actionNotNow: return .dismissRationale
        default: return .none
        }
    }

    /// The destination of a specific button on a specific banner: the same key can mean two things.
    /// `Try again` on `B05a` (no path) re-reads the monitor; on `B05b` (broker did not answer) it
    /// makes the one transport attempt.
    public static func intent(forBanner banner: ConversationBanner,
                              actionKey key: CopyKey) -> BannerIntent {
        switch (banner, key) {
        case (.offline, .actionTryAgain):
            return .recheckReachability
        default:
            return intent(forActionKey: key)
        }
    }

    /// The primary action of a banner. `.none` when the banner renders no action row (`§7.3`).
    public static func intent(forBanner banner: ConversationBanner) -> BannerIntent {
        guard let key = banner.actionKey else { return .none }
        return intent(forBanner: banner, actionKey: key)
    }

    /// The second, non-destructive action of a banner.
    public static func secondaryIntent(forBanner banner: ConversationBanner) -> BannerIntent {
        guard let key = banner.secondaryActionKey else { return .none }
        return intent(forBanner: banner, actionKey: key)
    }
}
