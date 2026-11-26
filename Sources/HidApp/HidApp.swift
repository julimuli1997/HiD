import AVFAudio
import Combine
import HidCore
import SwiftUI

@main
struct HidApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ConversationView(model: model)
                .task { model.start() }
                // §9.1/§9.3: leaving the app ends the turn; nothing is resumed on return.
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active: model.handleScenePhase(.active)
                    case .inactive: model.handleScenePhase(.inactive)
                    case .background: model.handleScenePhase(.background)
                    @unknown default: break
                    }
                }
                // §9.2: an interruption behaves exactly like leaving the app.
                .onReceive(NotificationCenter.default.publisher(
                    for: AVAudioSession.interruptionNotification
                )) { notification in
                    guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                          AVAudioSession.InterruptionType(rawValue: raw) == .began
                    else { return }
                    model.handleInterruption(.interruption)
                }
                // Route change: only a route that takes the input away ends the turn. The app's
                // own session setup posts one of these on every turn start, so a blind mapping to
                // `.interruption` cancelled every turn (measured on `your-phone`, 2026-11-26).
                .onReceive(NotificationCenter.default.publisher(
                    for: AVAudioSession.routeChangeNotification
                )) { notification in
                    model.handleAudioRouteChange(
                        rawReason: notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                    )
                }
        }
    }
}
