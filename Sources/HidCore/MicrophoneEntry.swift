import Foundation

/// What the SET-1 `Microphone access` row does when it is tapped (base §10, delta §4).
///
/// Base §10 prescribed "Microphone (opens iOS Settings when the status is Off)". That sentence
/// holds only for a permission iOS has already asked about: until the app has raised the system
/// prompt once, the app's page in iOS Settings carries **no** Microphone row, because iOS lists a
/// permission only after it has been requested. On a fresh install (`mic == .undetermined` — which
/// is not "Off", it is "never asked") the tap therefore opened a page that could grant nothing,
/// and the microphone could not be enabled from inside the app.
///
/// `undetermined` is the only state where the app itself must act, because the app is the only
/// thing that can raise the prompt: the row presents `P1`, and `P1`'s `Continue` hands over to
/// iOS (delta §4.1/§4.2). The decision lives here, not in the view, so it is assertable without
/// UIKit and cannot drift between the row and its regression check.
public enum MicrophoneRowAction: String, Sendable, Equatable, CaseIterable {
    /// `undetermined`: present `P1`, whose `Continue` raises the native prompt. Never a Settings
    /// hop — that page has nothing to toggle yet.
    case requestPermission
    /// `denied`: the toggle exists in iOS Settings and iOS will not prompt a second time
    /// (base §7.4), so Settings is the only route that can still change the state.
    case openSystemSettings
    /// `restricted`: Screen Time / MDM. No prompt is possible and Settings cannot grant it
    /// (base §7.3), so the row explains instead of pointing at a control.
    case explainRestriction
    /// `granted`: a status row. No prompt, no hop, no second request.
    case statusOnly
}

/// The one place the row's action is decided. `MicPermission` is the only input.
public enum MicrophoneRowPolicy {
    public static func action(for mic: MicPermission) -> MicrophoneRowAction {
        switch mic {
        case .undetermined: .requestPermission
        case .denied: .openSystemSettings
        case .restricted: .explainRestriction
        case .granted: .statusOnly
        }
    }
}
