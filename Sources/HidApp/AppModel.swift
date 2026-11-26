import AVFoundation
import Foundation
import HidCore
import Observation

#if canImport(UIKit)
import UIKit
#endif

/// The single owner of turn state in the app (client adapter: "one actor owns turn state").
/// It holds the immutable-by-Copy `AppState`, feeds every event through the pure
/// `ConversationMachine`, and performs the returned effects. All UI reads `state`.
@MainActor
@Observable
final class AppModel {

    private(set) var state = AppState()
    /// §12.2 announcement channel for VoiceOver.
    private(set) var announcement: String?
    /// Typed draft, session-only (§8.3).
    var typedDraft: String = ""
    /// `specGapTrail` is mirrored here so the diagnostics screen can show it.
    var diagnosticsSink: DiagnosticSink = ConsoleDiagnosticSink()

    private let machine: ConversationMachine
    /// The spec-gap policy in force (provisional answers to B1–B6), exposed for the UI.
    var policy: SpecGapPolicy { machine.env.policy }
    private let capture: AudioCapturing
    private let speaker: SpeechPlaying
    private let broker: BrokerSession
    private let permissions: MicrophonePermissionProviding
    private var ticker: Task<Void, Never>?
    private var fence = EventFence()

    init(
        machine: ConversationMachine = ConversationMachine(),
        capture: AudioCapturing = AudioCapture(),
        speaker: SpeechPlaying = SpeechPlayer(),
        broker: BrokerSession = BrokerSession(),
        permissions: MicrophonePermissionProviding = AVMicrophonePermission()
    ) {
        self.machine = machine
        self.capture = capture
        self.speaker = speaker
        self.broker = broker
        self.permissions = permissions
        state.uiLanguage = Self.preferredChromeLanguage()
        state.now = Date()
    }

    func start() {
        refreshMicrophonePermission()
        refreshBrokerConfiguration()
        startTicking()
        installBrokerHandler()
    }

    /// `onEvent` is actor state, so it is installed through the actor's own setter: a
    /// cross-actor `broker.onEvent = …` does not compile under Swift 6 strict
    /// concurrency. The hop is one suspension and never blocks the event stream.
    private func installBrokerHandler() {
        let handler: @Sendable (ServerEvent) async -> Void = { [weak self] event in
            await self?.receive(event)
        }
        Task { [broker] in
            await broker.setEventHandler(handler)
        }
    }

    func stop() {
        ticker?.cancel()
        ticker = nil
        capture.stop()
        speaker.stop()
    }

    // MARK: dispatching

    func send(_ action: Action) {
        if case .tick(let now) = action {
            state.now = now
        } else {
            state.now = Date()
        }
        let effects = machine.reduce(&state, action)
        perform(effects)
    }

    private func tick() {
        let effects = machine.reduce(&state, .tick(Date()))
        perform(effects)
    }

    private func startTicking() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.tick()
            }
        }
    }

    // MARK: effects

    private func perform(_ effects: [Effect]) {
        for effect in effects {
            switch effect {
            case .presentRationale:
                // The first talk tap shows the rationale sheet (§7.1); the system prompt
                // follows only after `Continue`.
                break

            case .requestSystemMicPermission:
                Task { await requestSystemPermission() }

            case .openCapture(let turnID, let direction):
                beginCapture(turnID: turnID, direction: direction)

            case .closeCapture:
                capture.stop()
                state.lastPlaybackEndedAt = state.lastPlaybackEndedAt

            case .sendStart(let turnID, let direction):
                Task { await broker.startTurn(turnID: turnID, direction: direction) }

            case .sendEnd(let turnID, let reason):
                Task { await broker.endTurn(turnID: turnID, reason: reason) }

            case .sendCancel(let turnID, let reason):
                Task { await broker.cancelTurn(turnID: turnID, reason: reason) }

            case .requestTranslation(let turnID, let text, let direction):
                Task {
                    do {
                        let translated = try await broker.translate(text: text, direction: direction)
                        await MainActor.run { self.send(.translationSucceeded(turnID: turnID, text: translated)) }
                    } catch {
                        let failure = Self.failure(for: error)
                        await MainActor.run { self.send(.translationFailed(turnID: turnID, failure: failure)) }
                    }
                }

            case .cancelTranslation(let turnID):
                Task { await broker.cancelTurn(turnID: turnID, reason: .user) }

            case .prepareSpeech(let turnID, let text, let locale):
                Task {
                    do {
                        try await speaker.prepare(text: text, locale: locale)
                        await MainActor.run { self.send(.audioPrepared(turnID: turnID)) }
                    } catch SpeechError.noVoiceForLocale {
                        // §Delta 3: no broker TTS to fall back to. The turn keeps its text and
                        // the card explains the local fix.
                        await MainActor.run { self.send(.voiceUnavailable(turnID: turnID)) }
                    } catch {
                        await MainActor.run { self.send(.audioUnavailable(turnID: turnID)) }
                    }
                }

            case .startPlayback(let turnID, _):
                Task {
                    do {
                        try await speaker.play()
                    } catch {
                        await MainActor.run { self.send(.audioUnavailable(turnID: turnID)) }
                    }
                }

            case .stopPlayback:
                speaker.stop()

            case .announce(let text):
                announcement = text
                AccessibilityAnnouncer.post(text)

            case .toast:
                break

            case .specGap(let gapID):
                diagnosticsSink.record(DiagnosticEvent(name: .specGap, [.gap: gapID.rawValue]))

            case .diagnostic(let event):
                diagnosticsSink.record(event)
            }
        }
    }

    // MARK: capture

    private func beginCapture(turnID: TurnID, direction: Direction) {
        do {
            try capture.start(
                onFrame: { [weak self] frame in
                    Task { await self?.broker.sendAudio(frame: frame) }
                },
                onVoicedFrame: { [weak self] in
                    // Client-owned truth for a partial-free ASR stage: one released voiced
                    // frame is one 20 ms unit of speech the broker will actually decode.
                    Task { @MainActor in self?.send(.captureVoiced(frames: 1)) }
                },
                onEnd: { [weak self] reason in
                    await MainActor.run {
                        guard let self else { return }
                        self.send(reason == .vad ? .vadEnded : .stopTapped)
                    }
                }
            )
        } catch CaptureError.microphoneDenied {
            send(.micPermissionChanged(.denied))
        } catch {
            // A capture failure with a permission grant is a device problem: end the turn
            // rather than leaving a phantom "listening" card on screen.
            send(.backgrounded)
        }
    }

    // MARK: broker events

    private func receive(_ event: ServerEvent) async {
        let live = Set(state.turns.map(\.id))
        switch fence.accept(event, activeTurnID: state.activeTurnID, liveTurnIDs: live) {
        case .duplicateOrOutOfOrder, .staleTurn:
            return
        case .deliver:
            break
        }

        switch event {
        case .ready:
            break
        case .partial(let turnID, _, let text, _):
            send(.partial(text))
            _ = turnID
        case .asrFinal(let turnID, _, let text, _, _, _):
            send(.asrFinal(turnID: turnID, text: text))
        case .mtFinal(let turnID, _, let text, _, _, _):
            send(.translationSucceeded(turnID: turnID, text: text))
        case .error(let code, _, let turnID, _, _, _):
            handle(errorCode: code, turnID: turnID)
        }
    }

    private func handle(errorCode: ErrorCode, turnID: TurnID?) {
        switch RecoveryMap.recovery(for: errorCode) {
        case .noSpeech, .localModeForSession, .backoff, .clientBug,
             .internalFallback, .pairUnavailable, .audioUnavailable:
            if let turnID {
                send(.translationFailed(turnID: turnID, failure: .serviceUnavailable))
            }
        case .failTurn(let failure):
            if let turnID { send(.translationFailed(turnID: turnID, failure: failure)) }
        case .rejectUtterance:
            if let turnID { send(.translationFailed(turnID: turnID, failure: .couldNotProcess)) }
        case .localDecode:
            // ADR §4 rule 5: never promote a partial. Without the bundled whisper model
            // (provisioning gate) the honest outcome is a failed turn with the text kept.
            if let turnID { send(.translationFailed(turnID: turnID, failure: .timeout)) }
        }
    }

    // MARK: permissions and scene

    func refreshMicrophonePermission() {
        state.mic = permissions.current
    }

    private func requestSystemPermission() async {
        let granted = await permissions.request()
        send(.micPermissionChanged(granted ? .granted : .denied))
    }

    /// Called from the rationale sheet's `Continue` (§7.2). Rationale first, prompt second.
    func requestSystemPermissionNow() {
        Task { await requestSystemPermission() }
    }

    /// Typed fallback (§8.3). Text is already final, so it is translated once and spoken
    /// only on an explicit Play.
    func translateTyped(text: String, speaker: Speaker, completion: @escaping (String) -> Void) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let direction = Direction(speaker: speaker)
        Task {
            do {
                let translated = try await broker.translate(text: trimmed, direction: direction)
                await MainActor.run { completion(translated) }
            } catch {
                await MainActor.run { completion("Couldn't translate this text") }
            }
        }
    }

    /// True unless the device reports no usable network right now. Used only to fail a turn
    /// in place; the authoritative reachability signal comes from the broker response.
    func currentlyOnline() -> Bool {
        state.network == .online
    }

    // MARK: broker configuration — owner-entered, write-only token (Settings)

    /// Whether a usable broker token is provisioned. The value itself never reaches a view.
    private(set) var brokerTokenProvisioned = false
    /// The origin in force, for display only. `nil` while the fail-closed `*.invalid`
    /// placeholder from `Info.plist` is used (i.e. cloud mode is not configured).
    private(set) var brokerOrigin: String?
    /// One line of feedback for the Settings section. Content-free: it names the *shape*
    /// verdict, never an entered value.
    private(set) var brokerConfigurationMessage: String?

    /// Reads the configuration state. Called at launch and after every change; it never
    /// starts capture, a stream or playback.
    func refreshBrokerConfiguration() {
        Task { [weak self, broker] in
            let provisioned = await broker.tokenIsProvisioned()
            let origin = await broker.configuredOrigin()
            guard let self else { return }
            self.brokerTokenProvisioned = provisioned
            self.brokerOrigin = origin
            self.diagnosticsSink.record(DiagnosticEvent(
                name: .authToken,
                [.disposition: provisioned ? "provisioned" : "absent"]
            ))
        }
    }

    /// Stores a token the owner typed into Settings. The value goes straight to the Keychain:
    /// it is not echoed back, not put in `AppState`, not logged and never re-displayed.
    func saveBrokerToken(_ raw: String) {
        Task { [weak self, broker] in
            let result = await broker.provisionToken(raw)
            let provisioned = await broker.tokenIsProvisioned()
            guard let self else { return }
            self.brokerConfigurationMessage = AppModel.message(for: result)
            self.brokerTokenProvisioned = provisioned
            self.diagnosticsSink.record(DiagnosticEvent(
                name: .authToken,
                [.disposition: AppModel.disposition(for: result)]
            ))
        }
    }

    func clearBrokerToken() {
        Task { [weak self, broker] in
            await broker.forgetToken()
            guard let self else { return }
            self.brokerConfigurationMessage = nil
            self.brokerTokenProvisioned = false
            self.diagnosticsSink.record(DiagnosticEvent(name: .authToken, [.disposition: "cleared"]))
        }
    }

    /// Stores the approved HTTPS origin. Not a secret, but still never defaulted: without it
    /// the app keeps pointing at the fail-closed placeholder.
    func saveBrokerOrigin(_ raw: String) {
        Task { [weak self, broker] in
            let result = await broker.provisionOrigin(raw)
            let origin = await broker.configuredOrigin()
            guard let self else { return }
            self.brokerConfigurationMessage = AppModel.message(for: result)
            self.brokerOrigin = origin
        }
    }

    func clearBrokerOrigin() {
        Task { [weak self, broker] in
            await broker.forgetOrigin()
            guard let self else { return }
            self.brokerOrigin = nil
            self.brokerConfigurationMessage = nil
        }
    }

    /// Provisional copy (not in §17 — see `docs/SPEC-GAPS.md` p1). Says what happened, never
    /// what was entered.
    private static func message(for result: TokenProvisioningResult) -> String {
        switch result {
        case .saved:
            "Saved to this iPhone's Keychain."
        case .rejected(.tooShort):
            "Not saved — the token is too short."
        case .rejected(.tooLong):
            "Not saved — the token is too long."
        case .rejected(.containsWhitespace):
            "Not saved — the token contains a space. Paste the raw value only."
        case .rejected(.containsNonASCII):
            "Not saved — the token contains a non-ASCII character."
        case .rejected(.containsControlCharacter):
            "Not saved — the token contains a control character."
        case .rejected(.empty):
            "Not saved — nothing was entered."
        case .storageUnavailable:
            "Not saved — the Keychain refused the item."
        }
    }

    private static func message(for result: BrokerOriginProvisioningResult) -> String {
        switch result {
        case .saved:
            "Origin saved."
        case .rejected(.empty):
            "Not saved — nothing was entered."
        case .rejected(.notHTTPS):
            "Not saved — the address must start with https://."
        case .rejected(.malformed):
            "Not saved — that is not a valid address."
        case .rejected(.placeholder):
            "Not saved — that is the shipped placeholder, not a broker."
        case .rejected(.hasUserInfo):
            "Not saved — remove the user name and password from the address."
        case .rejected(.hasQueryOrFragment):
            "Not saved — use the bare origin, without a query or fragment."
        case .rejected(.hasPath):
            "Not saved — use the bare origin, without a path."
        }
    }

    private static func disposition(for result: TokenProvisioningResult) -> String {
        switch result {
        case .saved: "provisioned"
        case .rejected: "rejected"
        case .storageUnavailable: "store_unavailable"
        }
    }

    func handleScenePhase(_ phase: ScenePhaseKind) {
        switch phase {
        case .active:
            refreshMicrophonePermission()
            send(.foregrounded)
        case .inactive:
            break
        case .background:
            send(.backgrounded)
        }
    }

    func handleInterruption(_ reason: TurnIncompleteReason) {
        send(.interrupted(reason))
    }

    func handleReachability(_ online: Bool) {
        send(.reachabilityChanged(online ? .online : .offline))
    }

    // MARK: copy

    func copy(_ key: CopyKey) -> String {
        CopyDeck.resolve(key, language: state.uiLanguage).text
    }

    func copyEntry(_ key: CopyKey) -> CopyEntry {
        CopyDeck.resolve(key, language: state.uiLanguage)
    }

    /// §Delta 1: what the card says while the client is capturing and the server has produced no
    /// text yet (a partial-free ASR stage answers only after Stop).
    func listeningHint() -> String {
        CopyDeck.listeningWithoutTranscript(language: state.uiLanguage).text
    }

    /// §Delta 3: no installed voice matches the turn's target locale exactly. Names the language
    /// and the one place a voice can be added — never a server, never a cloud voice.
    func noVoiceHint(for turn: Turn) -> String {
        CopyDeck.noVoiceInstructions(target: turn.direction.target, language: state.uiLanguage).text
    }

    private static func preferredChromeLanguage() -> UILanguage {
        // §10: system language if it is HU or DE, otherwise English.
        switch Locale.current.language.languageCode?.identifier {
        case "hu": .hungarian
        case "de": .german
        default: .english
        }
    }

    private static func failure(for error: Error) -> TranslationFailure {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost:
                return .noConnection
            case .timedOut:
                return .timeout
            default:
                return .serviceUnavailable
            }
        }
        return .serviceUnavailable
    }
}

enum ScenePhaseKind: Sendable {
    case active, inactive, background
}

enum CaptureError: Error {
    case microphoneDenied
    case audioSessionFailed
}

// MARK: - seams the app layer owns

/// Capture is a seam so the machine stays testable: the real implementation is
/// `AudioCapture` (AVAudioEngine + AVAudioConverter + VAD); tests never touch audio.
@MainActor
protocol AudioCapturing: AnyObject {
    /// `onVoicedFrame` fires for every frame the VAD gate **released** for upload and classified
    /// as voiced — the client's own evidence that speech happened, which the machine needs when
    /// the server emits no partials (`SPEECH-V1-LOCAL-DELTA` §2). It never carries audio or text.
    func start(
        onFrame: @escaping @Sendable (Data) -> Void,
        onVoicedFrame: @escaping @Sendable () -> Void,
        onEnd: @escaping @Sendable (EndReason) async -> Void
    ) throws
    func stop()
}

@MainActor
protocol SpeechPlaying: AnyObject {
    func prepare(text: String, locale: String) async throws
    func play() async throws
    func stop()
}

protocol MicrophonePermissionProviding: Sendable {
    var current: MicPermission { get }
    func request() async -> Bool
}

struct ConsoleDiagnosticSink: DiagnosticSink {
    func record(_ event: DiagnosticEvent) {
        // Coarse, content-free by construction (DiagnosticEvent has no content field).
        print(event.rendered())
    }
}

protocol DiagnosticSink: Sendable {
    func record(_ event: DiagnosticEvent)
}

@MainActor
enum AccessibilityAnnouncer {
    static func post(_ text: String) {
        #if canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: text)
        #endif
    }
}
