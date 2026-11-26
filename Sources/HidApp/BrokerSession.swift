import Foundation
import HidCore
import Network

/// One authenticated broker session: **static bearer token → one WSS conversation socket +
/// the two REST endpoints**. Nothing conversational is persisted anywhere.
///
/// Auth scope (ADR §11, owner override of 2026-11-24): this candidate is a personal-sideload
/// build for one iPhone. The token is provisioned out of band by the owner, stored device-only
/// in the Keychain (`BrokerTokenKeychain.swift`) and sent as `Authorization: Bearer …` on the
/// WSS upgrade and on the protected POSTs. There is **no** session handshake, no
/// `/v1/session{,/challenge}` call, no minted short-lived token and no fallback: when the
/// token is missing or refused, cloud mode fails closed with a visible error instead of
/// retrying unauthenticated or over a plaintext/http origin.
actor BrokerSession {

    /// Delivered on the app's main actor by `AppModel`; installed once via
    /// `setEventHandler(_:)` before any turn can start.
    private(set) var onEvent: (@Sendable (ServerEvent) async -> Void)?
    /// What the broker's side looks like, delivered as a content-free verdict (`C3` / `B05b` /
    /// `B05c`). Never carries a token, an origin or a payload.
    private(set) var onOutcome: (@Sendable (BrokerOutcome) async -> Void)?

    /// The `Info.plist` default. It ends in `.invalid` on purpose, so an unconfigured build
    /// cannot reach anything; the owner-entered origin in Settings overrides it.
    private let defaultConfiguration: BrokerConfiguration
    /// Non-secret configuration (scheme + host + optional path) from the **same** atomic item the
    /// token lives in (`KeychainBrokerOriginStore`); there is no second store.
    private let origins: any BrokerOriginStore
    private let tokens: any BrokerTokenStore
    private let redirectGuard: BrokerRedirectGuard
    private let transport: URLSession
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var sequence = ClientSequence()
    private var backoffUntil: Date?
    /// Latched once the broker refuses the credential. From then on the session makes **no**
    /// further cloud attempt until the token is re-provisioned explicitly in Settings; a
    /// rejected token is never retried on its own.
    private var authRejected = false
    /// Set once the current attempt has already produced an outcome, so one failure is reported
    /// once (no repeated announcements on retries inside the same attempt).
    private var attemptEmitted = false

    init(
        configuration: BrokerConfiguration = .fromBundle(),
        tokens: any BrokerTokenStore = KeychainBrokerTokenStore(),
        origins: any BrokerOriginStore = KeychainBrokerOriginStore()
    ) {
        self.defaultConfiguration = configuration
        self.tokens = tokens
        self.origins = origins
        let guardDelegate = BrokerRedirectGuard()
        self.redirectGuard = guardDelegate
        // Ephemeral: no cookie or credential cache. The delegate refuses every redirect, so
        // the bearer token cannot be replayed to an origin the owner never approved (ADR §8).
        self.transport = URLSession(
            configuration: .ephemeral,
            delegate: guardDelegate,
            delegateQueue: nil
        )
    }

    /// The origin in force right now: the owner-entered one when present, otherwise the
    /// fail-closed placeholder from the bundle. Re-read on every request, so saving an origin
    /// in Settings takes effect on the next turn without a relaunch and without restarting a
    /// stream.
    private var configuration: BrokerConfiguration {
        BrokerConfiguration(baseURL: origins.read() ?? defaultConfiguration.baseURL)
    }

    // MARK: session

    /// Installs the single event sink. Actor-isolated state can only be replaced from
    /// inside the actor, so this is the only legal way for `AppModel` (main actor) to
    /// hand its handler over; it does not suspend on I/O and cannot deadlock the
    /// receive loop (`handle(text:)` awaits the sink *outside* the property's storage).
    func setEventHandler(_ handler: (@Sendable (ServerEvent) async -> Void)?) {
        onEvent = handler
    }

    /// Installs the single outcome sink. Same rule as the event sink: actor state is replaced from
    /// inside the actor only.
    func setOutcomeHandler(_ handler: (@Sendable (BrokerOutcome) async -> Void)?) {
        onOutcome = handler
    }

    /// Clears the session latch after the owner replaced the credential. The latch exists so a
    /// refused token is never retried on its own; a deliberate re-provision is the only thing that
    /// clears it (and it claims nothing about whether the new token works).
    func resetAuthLatch() {
        authRejected = false
        attemptEmitted = false
    }

    /// The one and only credential path. Throws instead of degrading: an absent token is a
    /// configuration gap, not a reason to try an unauthenticated request.
    private func bearerToken() throws -> BrokerToken {
        guard !authRejected else { throw BrokerError.authRejected }
        return try StaticBrokerTokenProvider(store: tokens).token()
    }

    private func connectIfNeeded() async throws {
        if let socket, socket.state == .running { return }
        guard configuration.isConfigured else { throw BrokerError.notConfigured }
        if let backoffUntil, backoffUntil > Date() { throw BrokerError.backingOff }

        // The token is resolved *before* a socket exists, so an unauthenticated upgrade is
        // not representable in this code path.
        let token = try bearerToken()
        var request = URLRequest(url: configuration.conversationURL)
        request.setValue(
            BrokerTokenRules.authorizationValue(for: token),
            forHTTPHeaderField: "Authorization"
        )
        // ADR §5: the token is a header, never a query parameter.

        let socket = transport.webSocketTask(with: request)
        socket.resume()
        self.socket = socket
        sequence = ClientSequence()
        startReceiving(socket)
    }

    private func startReceiving(_ socket: URLSessionWebSocketTask) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await socket.receive()
                    guard let self else { return }
                    switch message {
                    case .string(let text):
                        await self.handle(text: Data(text.utf8))
                    case .data(let data):
                        await self.handle(text: data)
                    @unknown default:
                        break
                    }
                } catch {
                    await self?.handleDisconnect()
                    return
                }
            }
        }
    }

    private func handle(text: Data) async {
        guard let event = try? ServerEvent.decode(text) else {
            // A frame that does not match speech-v1 is a client/protocol bug; the turn is
            // aborted by the machine's fence, never guessed at.
            return
        }
        await onEvent?(event)
    }

    private func handleDisconnect() async {
        socket = nil
        if let last = lastTurnID {
            await onEvent?(.error(
                code: .wsProtocolViolation,
                stage: "protocol",
                turnID: last,
                seq: Int.max,
                message: "socket closed",
                retryable: false
            ))
        }
    }

    private var lastTurnID: TurnID?

    // MARK: turn frames

    func startTurn(turnID: TurnID, direction: Direction) async {
        do {
            try await connectIfNeeded()
            lastTurnID = turnID
            let frame = ClientControl.start(turnID: turnID, seq: sequence.take(), direction: direction)
            try await send(frame)
        } catch {
            await onEvent?(.error(
                code: BrokerError.code(for: error),
                stage: "auth",
                turnID: turnID,
                seq: Int.max,
                message: "start failed",
                retryable: false
            ))
        }
    }

    func sendAudio(frame: Data) async {
        guard let socket else { return }
        do {
            try await socket.send(.data(frame))
        } catch {
            await handleDisconnect()
        }
    }

    func endTurn(turnID: TurnID, reason: EndReason) async {
        let frame = ClientControl.end(turnID: turnID, seq: sequence.take(), reason: reason)
        try? await send(frame)
    }

    func cancelTurn(turnID: TurnID, reason: CancelReason) async {
        let frame = ClientControl.cancel(turnID: turnID, seq: sequence.take(), reason: reason)
        try? await send(frame)
    }

    private func send(_ control: ClientControl) async throws {
        guard let socket else { throw BrokerError.notConnected }
        let data = try control.jsonData()
        guard let text = String(data: data, encoding: .utf8) else { throw BrokerError.encoding }
        try await socket.send(.string(text))
    }

    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        lastTurnID = nil
    }

    // MARK: REST

    /// Typed input / Retry: the committed text only, never audio (ADR §5, §8.6).
    func translate(text: String, direction: Direction) async throws -> String {
        guard configuration.isConfigured else { throw BrokerError.notConfigured }
        let token = try bearerToken()
        var request = URLRequest(url: configuration.translateURL)
        request.httpMethod = "POST"
        request.setValue(
            BrokerTokenRules.authorizationValue(for: token),
            forHTTPHeaderField: "Authorization"
        )
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "text": text,
            "sourceLocale": direction.sourceLocale,
            "targetLocale": direction.targetLocale
        ])

        let (data, response) = try await transport.data(for: request)
        try check(response: response, data: data)
        let payload = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let translated = payload?["text"] as? String else { throw BrokerError.decoding }
        return translated
    }

    /// Non-2xx handling. The stable code drives the UI; the message is never parsed and never
    /// logged. A 401/403 or any `auth.*` code latches `authRejected`, so the same credential is
    /// not retried in this session.
    private func check(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw BrokerError.decoding }
        guard (200..<300).contains(http.statusCode) else {
            if let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let code = payload["code"] as? String,
               let wireCode = ErrorCode(rawValue: code) {
                if ErrorRegistry.entry(for: wireCode).stage == "auth" {
                    authRejected = true
                }
                attemptEmitted = true
                if let outcome = BrokerOutcome.forCode(wireCode), Self.isSurfaceOutcome(outcome) {
                    awaitEmit(outcome)
                }
                throw BrokerError.remote(wireCode)
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                authRejected = true
                attemptEmitted = true
                awaitEmit(.credentialRejected)
                throw BrokerError.remote(.authUnauthorized)
            }
            // An ingress 5xx is a transport result (`B05b`), not a credential verdict (`§6.1`).
            attemptEmitted = true
            awaitEmit(.transportUnreachable)
            throw BrokerError.httpStatus(http.statusCode)
        }
    }

    /// Only the persistent verdicts are surfaced; everything else is turn-local.
    private static func isSurfaceOutcome(_ outcome: BrokerOutcome) -> Bool {
        switch outcome {
        case .credentialRejected, .serviceNotEnabled, .providerAuthFailed, .transportUnreachable: true
        case .turnLocal, .voiceUnavailable, .nothingHeard, .pairUnavailable: false
        }
    }

    /// Hands the verdict to the app's main actor without blocking the caller.
    private func awaitEmit(_ outcome: BrokerOutcome) {
        guard let onOutcome else { return }
        Task { await onOutcome(outcome) }
    }

    // MARK: transport attempt (`B05b`'s `Try again`, §2.6)

    /// One TCP + TLS attempt to the saved host and port, cancelled the instant the secure
    /// connection is `.ready`, 5 s timeout. **No application bytes, no HTTP request, no bearer.**
    ///
    /// Its only effect is `reachable` or `unreachable`: it never sets `C`, never renders `Verified`
    /// and never sends content. `Check connection` does not exist (§2.6).
    func probeTransport(timeoutMS: Int = 5_000) async -> Bool {
        guard let origin = origins.read(), let host = origin.host else { return false }
        let port = NWEndpoint.Port(rawValue: UInt16(origin.port ?? 443)) ?? 443
        let probe = TransportProbe()
        return await withCheckedContinuation { continuation in
            probe.install(continuation)
            let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tls)
            probe.attach(connection)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: probe.finish(true)
                case .failed, .cancelled: probe.finish(false)
                default: break
                }
            }
            connection.start(queue: probe.queue)
            probe.queue.asyncAfter(deadline: .now() + .milliseconds(timeoutMS)) { probe.finish(false) }
        }
    }

    // MARK: read-only configuration views

    /// Never returns the value — only whether a usable token exists.
    func tokenIsProvisioned() -> Bool {
        StaticBrokerTokenProvider(store: tokens).isProvisioned()
    }

    /// The origin in force for display, or `nil` while the fail-closed bundle placeholder is
    /// used. The UI shows the address again on re-entry (§2.2); it never shows the token.
    func configuredOrigin() -> String? {
        origins.read()?.absoluteString
    }
}

// MARK: - transport probe state

/// One-shot state for `probeTransport`. A class with a lock is the smallest correct shape here: the
/// continuation must be resumed exactly once from whichever of three queues wins, and Swift 6 will
/// not let a local function be captured by the `@Sendable` handlers.
private final class TransportProbe: @unchecked Sendable {
    let queue = DispatchQueue(label: "hid.transport-probe")
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var connection: NWConnection?
    private var finished = false

    func install(_ continuation: CheckedContinuation<Bool, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func attach(_ connection: NWConnection) {
        lock.lock()
        self.connection = connection
        lock.unlock()
    }

    func finish(_ reachable: Bool) {
        lock.lock()
        guard !finished, let continuation else {
            lock.unlock()
            return
        }
        finished = true
        let connection = self.connection
        self.continuation = nil
        lock.unlock()
        connection?.cancel()
        continuation.resume(returning: reachable)
    }
}

// MARK: - redirect guard

/// Refuses every HTTP redirect.
///
/// A redirect is the one way an `Authorization` header could be replayed to an origin the
/// owner never approved, so the request stops at the 3xx and the caller fails closed on the
/// non-2xx status instead of following it (ADR §8: no credential forwarding).
final class BrokerRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

// MARK: - configuration

struct BrokerConfiguration: Sendable {
    let baseURL: URL

    /// Cloud mode needs a provisioned **HTTPS** origin. The shipped placeholder ends in
    /// `.invalid`, and a plaintext `http://` origin is refused outright, so a build that was
    /// not provisioned cannot upload anything and cannot be downgraded to cleartext (ADR §8).
    var isConfigured: Bool {
        guard baseURL.scheme?.lowercased() == "https" else { return false }
        guard let host = baseURL.host, !host.isEmpty else { return false }
        return !host.hasSuffix(".invalid")
    }

    var conversationURL: URL { baseURL.appendingPathComponent("v1/conversation") }
    var translateURL: URL { baseURL.appendingPathComponent("v1/translate") }
    // No `synthesizeURL`: `/v1/synthesize` is closed in the local pipeline
    // (`422 tts.voice_unavailable`), and playback never calls a server
    // (`SPEECH-V1-LOCAL-DELTA` §4, ADR-003 §11.1(4)).

    static func fromBundle() -> BrokerConfiguration {
        let raw = Bundle.main.object(forInfoDictionaryKey: "BrokerBaseURL") as? String
            ?? "https://not-provisioned.invalid"
        return BrokerConfiguration(baseURL: URL(string: raw) ?? URL(string: "https://not-provisioned.invalid")!)
    }
}

enum BrokerError: Error {
    case notConfigured
    case notConnected
    case backingOff
    case encoding
    case decoding
    case httpStatus(Int)
    case remote(ErrorCode)
    /// The credential was refused earlier in this session; no further attempt is made.
    case authRejected

    static func code(for error: Error) -> ErrorCode {
        switch error {
        case BrokerError.notConfigured, BrokerError.remote(.cloudNotConfigured):
            .cloudNotConfigured
        case BrokerError.remote(let code):
            code
        case BrokerError.backingOff:
            .limitRate
        case BrokerError.authRejected:
            .authUnauthorized
        case is BrokerTokenError:
            // No credential, or a credential that cannot be used: cloud mode simply cannot
            // run. "Missing, malformed or unverifiable credentials" is the honest code, and
            // there is no unauthenticated fallback to offer (client adapter §7).
            .authUnauthorized
        default:
            .authUnauthorized
        }
    }
}
