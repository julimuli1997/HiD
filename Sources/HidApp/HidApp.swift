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
                // Route change while capturing is an interruption too (ADR cancel reason).
                .onReceive(NotificationCenter.default.publisher(
                    for: AVAudioSession.routeChangeNotification
                )) { _ in
                    model.handleInterruption(.interruption)
                }
        }
    }
}
