import Foundation

/// Why `AVAudioSession` posted a route change.
///
/// `HidCore` cannot import AVFoundation, so the app layer maps
/// `AVAudioSession.RouteChangeReason` onto this type and the *policy* stays testable here.
public enum AudioRouteReason: String, Sendable, Equatable, CaseIterable {
    case unknown
    case newDeviceAvailable
    case oldDeviceUnavailable
    case categoryChange
    case override
    case wakeFromSleep
    case noSuitableRouteForCategory
    case routeConfigurationChange
}

/// Which route changes end a capturing turn.
///
/// The app configures the audio session on every turn start
/// (`AVAudioSession.setCategory(.record, …)` + `setActive(true)`), and that call posts a
/// route-change notification of its own. Treating *every* reason as an interruption made each
/// turn cancel the microphone it had just opened: on `your-phone` (2026-11-26) three consecutive
/// turns ended with `cancel reason=route_change` in under a second and no `asr.final` was ever
/// produced. Only a route that takes the input away may end a turn; the app's own configuration
/// is inert.
public enum AudioRoutePolicy {

    /// `true` when the route change means the turn can no longer capture.
    public static func interruptsTurn(_ reason: AudioRouteReason) -> Bool {
        switch reason {
        case .oldDeviceUnavailable:
            // The input the turn was recording from is gone (headset unplugged, device removed).
            return true
        case .noSuitableRouteForCategory:
            // No input exists at all any more.
            return true
        case .unknown,
             .newDeviceAvailable,       // an extra input appeared — the active one still works
             .categoryChange,           // this app calling `setCategory`
             .override,                 // output override (e.g. a route picker)
             .wakeFromSleep,
             .routeConfigurationChange: // this app calling `setActive` / a re-configuration
            return false
        }
    }
}
