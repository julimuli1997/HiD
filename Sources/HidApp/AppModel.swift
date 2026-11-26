import AVFoundation
import Foundation
import HidCore
import Network
import Observation

#if canImport(UIKit)
import UIKit
#endif

/// The single owner of turn state in the app. It holds the immutable-by-copy `AppState`, feeds every
/// event through the pure `ConversationMachine`, and performs the returned effects. All UI reads
/// `state`.
///
/// The v1.2 surfaces live here too, and only here: the setup service (one atomic Keychain item), the
/// consent transitions, the broker-outcome bridge and the two playback paths. Views may *read* the
/// model and *send* actions; they never decide what happens next.
@MainActor
@Observable
final class AppModel {

    private(set) var state = AppState()
    /// The one announcement channel for VoiceOver (§9.6: from a transition, never from a body).
    private(set) var announcement: String?
    var diagnosticsSink: DiagnosticSink = ConsoleDiagnosticSink()

    private let machine: ConversationMachine
    var policy: SpecGapPolicy { machine.env.policy }
    private let capture: AudioCapturing
    private let speaker: SpeechPlaying
    private let broker: BrokerSession
    private let permissions: MicrophonePermissionProviding
    private let setups: BrokerSetupService
    /// Ordinary preferences that survive process death (`DurableSettings`). Nothing else does.
    private let settings: any DurableSettingsStore
    private var ticker: Task<Void, Never>?
    private var fence = EventFence()

    /// `C-ENTRY` state that is *not* app state: the address the owner is editing (shown again on
    /// re-entry; not a secret) and the last inline error. The token draft lives in the view and is
    /// cleared on submit, on leaving the screen and on `scenePhase != .active`.
    private(set) var storedAddress: String = ""
    private(set) var lastSaveOutcome: BrokerSaveOutcome?
    /// Set by a banner action that must push Settings (`B01`, `B02`, `B05c`); the view consumes it.
    private(set) var settingsRequest: SettingsEntry?
    private var reachability: ReachabilityMonitor?

    init(
        machine: ConversationMachine = ConversationMachine(),
        capture: AudioCapturing = AudioCapture(),
        speaker: SpeechPlaying = SpeechPlayer(),
        broker: BrokerSession = BrokerSession(),
        permissions: MicrophonePermissionProviding = AVMicrophonePermission(),
        setups: BrokerSetupService = BrokerSetupService(store: KeychainBrokerSetupStore()),
        settings: any DurableSettingsStore = FileDurableSettingsStore()
    ) {
        self.machine = machine
        self.capture = capture
        self.speaker = speaker
        self.broker = broker
        self.permissions = permissions
        self.setups = setups
        self.settings = settings
        state.uiLanguage = .english
        state.now = Date()
    }

    func start() {
        restoreDurableSettings()
        refreshMicrophonePermission()
        refreshBrokerSetup()
        refreshLocalCapability()
        startTicking()
        installBrokerHandlers()
        startReachability()
    }

    /// The one durable read of a launch. Ordinary preferences only: the credential comes from the
    /// Keychain, consent is session authority, and no conversation content is ever restored.
    private func restoreDurableSettings() {
        let outcome = SettingsPersistence.restore(into: &state, from: settings)
        diagnosticsSink.record(DiagnosticEvent(
            name: .settingsPersist, [.disposition: "load_\(outcome.rawValue)"]
        ))
    }

    /// `NWPathMonitor` is the only source of the `network` axis; without it `B05a` could never
    /// render. It never sends content: it only updates the axis and recomputes the slot.
    private func startReachability() {
        let monitor = ReachabilityMonitor { [weak self] online in
            Task { @MainActor in self?.handleReachability(online) }
        }
        monitor.start()
        reachability = monitor
    }

    /// Actor state is replaced from inside the actor only; one hop, no blocking.
    private func installBrokerHandlers() {
        let events: @Sendable (ServerEvent) async -> Void = { [weak self] event in
            await self?.receive(event)
        }
        let outcomes: @Sendable (BrokerOutcome) async -> Void = { [weak self] outcome in
            await self?.receive(outcome)
        }
        Task { [broker] in
            await broker.setEventHandler(events)
            await broker.setOutcomeHandler(outcomes)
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
            case .presentRationale, .presentConsentSheet:
                // Both sheets are driven by state (`pendingSpeaker` / `consent == .sheetOpen`), so a
                // re-render cannot present them twice.
                break

            case .requestSystemMicPermission:
                Task { await requestSystemPermission() }

            case .openCapture(let turnID, let direction):
                beginCapture(turnID: turnID, direction: direction)

            case .closeCapture:
                capture.stop()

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
                        send(.translationSucceeded(turnID: turnID, text: translated))
                        send(.authenticatedExchangeSucceeded)
                    } catch {
                        send(.translationFailed(turnID: turnID, failure: Self.failure(for: error)))
                    }
                }

            case .cancelTranslation(let turnID):
                Task { await broker.cancelTurn(turnID: turnID, reason: .user) }

            case .prepareSpeech(let turnID, let text, let locale):
                Task {
                    do {
                        try await speaker.prepare(text: text, locale: locale)
                        send(.audioPrepared(turnID: turnID))
                    } catch SpeechError.noVoiceForLocale {
                        // §Delta 3: there is no broker TTS to fall back to (`/v1/synthesize` is
                        // `422 tts.voice_unavailable`). The turn keeps its text and the card
                        // shows the local instructions instead.
                        send(.voiceUnavailable(turnID: turnID))
                    } catch {
                        send(.audioUnavailable(turnID: turnID))
                    }
                }

            case .startPlayback(let turnID, _):
                Task {
                    do {
                        try await speaker.play()
                        send(.playbackFinished(turnID: turnID))
                    } catch {
                        send(.audioUnavailable(turnID: turnID))
                    }
                }

            case .stopPlayback:
                speaker.stop()

            case .announce(let text):
                announcement = text
                AccessibilityAnnouncer.post(text)

            case .persistSettings:
                // One atomic write of the ordinary preferences. A failure keeps the previous file
                // byte-identical (`C5`) and is reported content-free; the switch keeps its value
                // for this session, exactly like a failed Keychain write keeps `config` unchanged.
                let saved = SettingsPersistence.persist(state, to: settings)
                diagnosticsSink.record(DiagnosticEvent(
                    name: .settingsPersist,
                    [.disposition: saved ? "saved" : "store_unavailable"]
                ))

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
                    // Client-owned truth for a partial-free ASR stage: one released voiced frame
                    // is one 20 ms unit of speech the broker will actually decode. A count only —
                    // never audio, never text.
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
            // A capture failure with a permission grant is a device problem: end the turn rather
            // than leaving a phantom "listening" card on screen.
            send(.backgrounded)
        }
    }

    // MARK: broker events and outcomes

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

    /// The broker's verdicts, mapped once (§6.2). Only a credential code may produce `C3`.
    private func receive(_ outcome: BrokerOutcome) async {
        switch outcome {
        case .credentialRejected:
            send(.credentialRejected)
        case .serviceNotEnabled:
            send(.brokerReachabilityChanged(.serviceNotEnabled))
        case .providerAuthFailed:
            send(.brokerReachabilityChanged(.providerAuthFailed))
        case .transportUnreachable:
            send(.brokerReachabilityChanged(.unreachable))
        case .turnLocal, .voiceUnavailable, .nothingHeard, .pairUnavailable:
            break
        }
    }

    private func handle(errorCode: ErrorCode, turnID: TurnID?) {
        guard let outcome = BrokerOutcome.forCode(errorCode) else {
            if let turnID { send(.translationFailed(turnID: turnID, failure: .serviceUnavailable)) }
            return
        }
        switch outcome {
        case .credentialRejected:
            send(.credentialRejected)
        case .serviceNotEnabled:
            send(.brokerReachabilityChanged(.serviceNotEnabled))
        case .providerAuthFailed:
            send(.brokerReachabilityChanged(.providerAuthFailed))
        case .transportUnreachable:
            send(.brokerReachabilityChanged(.unreachable))
        case .turnLocal(let failure):
            if let turnID { send(.translationFailed(turnID: turnID, failure: failure)) }
        case .voiceUnavailable:
            if let turnID { send(.voiceUnavailable(turnID: turnID)) }
        case .nothingHeard:
            // `F7` is decided by the broker (`asr.no_speech`, or `pcm.empty` for a turn the
            // client's own VAD gate silenced), never by an empty local text buffer.
            if let turnID { send(.nothingHeard(turnID: turnID)) }
        case .pairUnavailable:
            // The one producer of the pair signal in this candidate: a real `mt.unsupported_pair`
            // answer. Never inferred from a failed recognition.
            send(.pairAvailabilityChanged(.unavailable))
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

    /// Called from the rationale sheet's `Continue` (base §7.2). Rationale first, prompt second.
    func requestSystemPermissionNow() {
        Task { await requestSystemPermission() }
    }

    func handleScenePhase(_ phase: ScenePhaseKind) {
        switch phase {
        case .active:
            refreshMicrophonePermission()
            // The Keychain item and the durable preferences are re-read on every return to the
            // foreground: the read is local, starts nothing, and keeps the screen from showing a
            // stale `C0` after a transient `errSecInteractionNotAllowed`.
            refreshBrokerSetup()
            send(.foregrounded)
            // `T69`: re-read the axes and recompute; no capture, no sheet, no probe.
            if state.consent == .sheetOpen { send(.consentSheetClosed) }
        case .inactive:
            break
        case .background:
            send(.backgrounded)
        }
    }

    func handleInterruption(_ reason: TurnIncompleteReason) {
        send(.interrupted(reason))
    }

    /// A route change from `AVAudioSession`. This layer only maps; the **policy** decides whether
    /// the turn ends (`AudioRoutePolicy`). The app's own `setCategory`/`setActive` posts
    /// `.categoryChange`/`.routeConfigurationChange` on every turn start, and mapping those to an
    /// interruption cancelled every turn before its first frame (measured on `your-phone`).
    func handleAudioRouteChange(rawReason: UInt?) {
        send(.audioRouteChanged(AudioRouteReason(rawReason)))
    }

    func handleReachability(_ online: Bool) {
        send(.reachabilityChanged(online ? .online : .offline))
    }

    // MARK: setup (`C-ENTRY`, §2)

    private func refreshBrokerSetup() {
        switch setups.readState() {
        case .present:
            // A re-read never demotes `config`: `C2`/`C3` are facts about real responses, and only
            // a save, a clear or a credential code may change them.
            if !state.brokerConfig.showsSetUpPill { state.brokerConfig = .saved }
            storedAddress = setups.storedOrigin()?.absoluteString ?? ""
            diagnosticsSink.record(DiagnosticEvent(name: .authToken, [.disposition: "provisioned"]))
        case .absent:
            state.brokerConfig = .notSetUp
            storedAddress = ""
            diagnosticsSink.record(DiagnosticEvent(name: .authToken, [.disposition: "absent"]))
        case .unreadable:
            // A failed read is **not** evidence that the owner never configured anything. Leave the
            // axis and the address exactly as they are instead of rewriting them to `C0` with an
            // empty field — that rewrite is what makes a good configuration look like it vanished.
            // The OSStatus is not rendered anywhere; only the disposition is recorded.
            diagnosticsSink.record(DiagnosticEvent(
                name: .authToken, [.disposition: "store_unavailable"]
            ))
        }
    }

    private func refreshLocalCapability() {
        // `L01`: no on-device engine is built into this candidate, and an unbuilt or unverified
        // capability is identical (fail closed).
        send(.localCapabilityChanged(.unbuilt))
    }

    /// True when an item is stored — the only thing the UI may know about the secret.
    var hasStoredBrokerItem: Bool {
        setups.hasStoredItem()
    }

    /// `Save` / `Replace token`: one atomic write, `C2 → C1`, no probe, no success claim (§2.4).
    @discardableResult
    func saveBroker(address: String, token: String) -> BrokerSaveOutcome {
        let outcome = setups.save(address: address, tokenField: token)
        lastSaveOutcome = outcome
        switch outcome {
        case .saved:
            storedAddress = setups.storedOrigin()?.absoluteString ?? ""
            send(.brokerConfigChanged(.saved))
            Task { await broker.resetAuthLatch() }
            announce(CopyDeck.resolve(.a11yAnnounceBrokerSaved).text)
            diagnosticsSink.record(DiagnosticEvent(name: .authToken, [.disposition: "saved"]))
        case .rejectedAddress, .rejectedToken:
            break
        case .storageFailed:
            // `C5`: transient, UI-only; `config` unchanged, previous item byte-identical.
            diagnosticsSink.record(DiagnosticEvent(name: .authToken, [.disposition: "store_unavailable"]))
        }
        return outcome
    }

    /// `Clear` (confirmed): deletes the single item, `config → C0`, `B01` applies. No server-side
    /// revocation is claimed anywhere (§2.4).
    func clearBroker() {
        _ = setups.clear()
        storedAddress = ""
        lastSaveOutcome = nil
        send(.brokerConfigChanged(.notSetUp))
        Task { [broker] in
            await broker.resetAuthLatch()
            await broker.disconnect()
        }
        diagnosticsSink.record(DiagnosticEvent(name: .authToken, [.disposition: "cleared"]))
    }

    // MARK: consent (§3)

    var isConsentSheetPresented: Bool {
        get { state.consent == .sheetOpen }
        set { if !newValue { send(.consentSheetClosed) } }
    }

    func openConsentSheet() {
        send(.consentSheetOpened)
    }

    func grantConsent() {
        send(.grantConsent)
    }

    func declineConsent() {
        send(.declineConsent)
    }

    func revokeConsent() {
        send(.revokeConsent)
        diagnosticsSink.record(DiagnosticEvent(name: .clearConfirmed, [.disposition: "consent_revoked"]))
    }

    /// The sheet's rows, in traversal order: three disclosure pairs, plus the voice row only when
    /// the exact target voice is missing (§3.2).
    var consentSheetRows: [(hu: String, de: String)] {
        var rows: [(String, String)] = []
        for set in [PairedSet.consentRowLeaves, .consentRowProcessors, .consentRowRetention] {
            rows.append((CopyDeck.resolve(set, language: .hungarian).text,
                         CopyDeck.resolve(set, language: .german).text))
        }
        if localVoice(for: .german) == .missing || localVoice(for: .hungarian) == .missing {
            rows.append((CopyDeck.resolve(.consentRowVoice, language: .hungarian).text,
                         CopyDeck.resolve(.consentRowVoice, language: .german).text))
        }
        return rows
    }

    // MARK: playback (§7)

    /// `local.voice(target)` for a language: an **exact** locale match only (`de-AT` ≠ `de-DE`).
    func localVoice(for language: Language) -> LocalVoice {
        SpeechPlayer.exactVoice(for: language.locale) == nil ? .missing : .exact
    }

    /// Local playback of a completed card. Needs no consent and no network (no egress).
    func play(turnID: TurnID) {
        guard let turn = state.turn(turnID) else { return }
        state.localVoice = localVoice(for: turn.direction.target)
        send(.playTapped(turnID))
    }

    func pausePlayback() {
        send(.pauseTapped)
    }

    /// `B05b`'s `Try again`: one TCP + TLS attempt, no application bytes (§2.6).
    func tryTransportAgain() {
        Task { [broker] in
            let reachable = await broker.probeTransport()
            send(reachable ? .transportAttemptSucceeded : .transportAttemptFailed)
        }
    }

    // MARK: banner actions, all of which only navigate or re-read (§5.5)

    /// `Open Settings` (`B01`, `B02`, `B05c`). It pushes `SET-1`; it never starts a turn, retries
    /// anything or focuses a field.
    func openAppSettings() {
        settingsRequest = .service
    }

    /// `E1-mic-denied`'s `Open iOS Settings`, and the `SET-1` row for a **denied** permission: the
    /// one destination that is the iOS Settings app. It is a different door from `openAppSettings()`
    /// and the deck spells it differently ("Open iOS Settings" vs "Open Settings").
    func openIOSSettings() {
        #if canImport(UIKit)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #endif
    }

    func clearSettingsRequest() {
        settingsRequest = nil
    }

    /// `B05a`'s `Try again`: re-reads reachability only. The monitor answers; nothing is sent.
    func recheckReachability() {
        handleReachability(reachability?.isOnline ?? (state.network.hasPath))
        diagnosticsSink.record(DiagnosticEvent(
            name: .reachabilityChange, [.stage: "manual", .network: state.network.rawValue]
        ))
    }

    /// `F5`'s base `Check again`: re-reads the pair **signal**. In this candidate the only producer
    /// of `unavailable` is an `mt.unsupported_pair` answer, so a re-read can only clear a stale
    /// flag — it never turns a failed recognition into a pair verdict.
    func refreshPairSignal() {
        send(.pairAvailabilityChanged(.available))
        diagnosticsSink.record(DiagnosticEvent(name: .pairAvailabilityChange, [.pair: "reread"]))
    }

    // MARK: copy

    func copy(_ key: CopyKey) -> String {
        CopyDeck.resolve(key).text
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

    func copyEntry(_ key: CopyKey) -> CopyEntry {
        CopyDeck.resolve(key)
    }

    func paired(_ set: PairedSet, _ language: UILanguage) -> String {
        CopyDeck.resolve(set, language: language).text
    }

    /// The value both talk buttons carry while the dock is disabled (`a11y.value.unavailable.reason`).
    var talkButtonValue: String {
        state.dockCaption().buttonValue
    }

    private func announce(_ text: String) {
        announcement = text
        AccessibilityAnnouncer.post(text)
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

/// Capture is a seam so the machine stays testable: the real implementation is `AudioCapture`
/// (AVAudioEngine + AVAudioConverter + VAD); tests never touch audio.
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

/// Playback has exactly one path in the local pipeline: an **exact** locale Apple voice, or the
/// text. There is no broker TTS to fall back to (`/v1/synthesize` answers
/// `422 tts.voice_unavailable`), so a missing voice is reported as `.noVoiceForLocale` and the
/// card explains the local fix (§Delta 3).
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

/// The `network` axis. Only a path change is reported; the monitor never touches the socket and
/// never sends a byte, so it cannot become a probe.
final class ReachabilityMonitor: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "hid.reachability")
    private let onChange: @Sendable (Bool) -> Void
    private(set) var isOnline = true

    init(onChange: @escaping @Sendable (Bool) -> Void) {
        self.onChange = onChange
    }

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let online = path.status == .satisfied
            if online != self.isOnline {
                self.isOnline = online
                self.onChange(online)
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}

/// Maps the `AVFoundation` reason onto the core type. `HidCore` cannot import AVFoundation, and
/// the decision that matters (`AudioRoutePolicy`) lives there and is unit-tested on Linux.
/// An unrecognised raw value becomes `.unknown`, which the policy treats as inert: a route change
/// the OS invents later must never kill a turn that is capturing correctly.
private extension AudioRouteReason {
    init(_ raw: UInt?) {
        guard let raw, let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else {
            self = .unknown
            return
        }
        switch reason {
        case .newDeviceAvailable: self = .newDeviceAvailable
        case .oldDeviceUnavailable: self = .oldDeviceUnavailable
        case .categoryChange: self = .categoryChange
        case .override: self = .override
        case .wakeFromSleep: self = .wakeFromSleep
        case .noSuitableRouteForCategory: self = .noSuitableRouteForCategory
        case .routeConfigurationChange: self = .routeConfigurationChange
        case .unknown: self = .unknown
        @unknown default: self = .unknown
        }
    }
}
