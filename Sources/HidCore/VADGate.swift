import Foundation

/// What the gate decided about one 20 ms frame.
public enum GateDecision: Sendable, Equatable {
    /// Not enough voiced frames yet — the frame only lives in the pre-roll ring.
    case buffering
    /// The debounce was satisfied: emit the pre-roll plus this frame.
    case opened(preRollFrames: Int)
    /// Gate already open: emit this frame.
    case sending
    /// Trailing silence reached the endpoint threshold.
    case ended(EndReason)
    /// The 20 s / 640 000 B cap was reached; capture stops here.
    case capped
    /// No speech within the timeout: nothing is sent.
    case discarded
    /// The gate is finished; further frames are ignored.
    case ignoring
}

/// Client-side voice-activity gate (client adapter §2, vectors TV-01…TV-05).
///
/// The gate owns *policy*, not audio: it is fed one boolean per 640-byte frame and decides
/// when to start uploading, when to stop, and when the turn was never speech at all. That
/// keeps the hard part (debounce, pre-roll, endpointing, cap) testable without an audio
/// engine, while the actual voiced/unvoiced classification stays a one-function C shim
/// (WebRTC VAD, mode 2).
public struct VADGate: Sendable {
    public struct Config: Sendable, Equatable {
        public var frameBytes: Int = 640
        public var frameMS: Int = 20
        public var sampleRateHz: Int = 16_000
        /// Sliding window used by the open rule.
        public var windowFrames: Int = 5
        /// Voiced frames required inside the window to open (3 of 5 = 60 ms).
        public var openVotes: Int = 3
        /// 200 ms ring buffer armed at Start.
        public var preRollFrames: Int = 10
        /// 5000 ms of trailing silence ends the turn.
        ///
        /// The client adapter pins 360 ms (TV-04) — shorter than an ordinary breath pause, so a
        /// normal sentence was cut mid-word on `your-phone`. The owner then asked twice for pauses
        /// to be possible at all; 1200 ms was still "far too short" for him, so the endpoint now
        /// sits at 5 s. `Stop` still ends the turn immediately, so this is only the fallback for a
        /// speaker who simply stops talking.
        /// Client-side policy value; the wire contract is unchanged (`end(reason="vad")` is still
        /// what leaves the phone).
        public var endSilenceMS: Int = 5_000
        /// 640 000 B = 20 s including pre-roll.
        public var pcmCapBytes: Int = 640_000
        /// 5 s without a voiced frame → back to Ready, nothing sent.
        public var noSpeechTimeoutMS: Int = 5_000

        public init() {}

        public var endSilenceFrames: Int { endSilenceMS / frameMS }
        public var pcmCapFrames: Int { pcmCapBytes / frameBytes }
        public var noSpeechTimeoutFrames: Int { noSpeechTimeoutMS / frameMS }
    }

    public let config: Config

    private var ring: [Bool] = []
    /// Ring of recent voiced/unvoiced decisions, most recent last.
    private var window: [Bool] = []
    private var silenceRun = 0
    private var framesSeen = 0
    private var emitted = 0
    private var open = false
    private var finished = false

    public init(config: Config = Config()) {
        self.config = config
        self.ring.reserveCapacity(config.preRollFrames)
        self.window.reserveCapacity(config.windowFrames)
    }

    public var isOpen: Bool { open }
    public var hasEnded: Bool { finished }
    public var framesEmitted: Int { emitted }
    public var bytesEmitted: Int { emitted * config.frameBytes }

    public mutating func consume(frameIsVoiced: Bool) -> GateDecision {
        guard !finished else { return .ignoring }

        framesSeen += 1
        push(&window, frameIsVoiced, limit: config.windowFrames)

        if open {
            // The cap counts every frame that would be uploaded, pre-roll included.
            if emitted >= config.pcmCapFrames { return finish(.capped) }

            if frameIsVoiced {
                silenceRun = 0
                emitted += 1
                return .sending
            }

            silenceRun += 1
            // Trailing silence still belongs to the turn until the endpoint threshold.
            emitted += 1
            if silenceRun >= config.endSilenceFrames {
                return finish(.ended(.vad))
            }
            return .sending
        }

        // Closed: keep a bounded pre-roll and watch for the opening debounce.
        push(&ring, frameIsVoiced, limit: config.preRollFrames)

        let votes = window.filter { $0 }.count
        if votes >= config.openVotes {
            open = true
            silenceRun = 0
            let preRoll = ring.count        // everything already buffered, ≤ 200 ms
            emitted = min(preRoll + 1, config.pcmCapFrames)
            return .opened(preRollFrames: preRoll)
        }

        // No speech at all within the timeout: nothing is ever sent.
        if framesSeen >= config.noSpeechTimeoutFrames {
            return finish(.discarded)
        }

        return .buffering
    }

    /// Stop the turn from the outside (Stop button, background, interruption, overflow).
    public mutating func close() {
        guard !finished else { return }
        finished = true
        open = false
    }

    private mutating func finish(_ decision: GateDecision) -> GateDecision {
        finished = true
        open = false
        return decision
    }

    private func push(_ buffer: inout [Bool], _ value: Bool, limit: Int) {
        buffer.append(value)
        if buffer.count > limit { buffer.removeFirst(buffer.count - limit) }
    }
}
