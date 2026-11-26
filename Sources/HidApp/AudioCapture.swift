import AVFoundation
import Foundation
import HidCore

/// Classifies one 640-byte frame as voiced / unvoiced.
///
/// ADR §2/§10 pin **WebRTC VAD, aggressiveness mode 2**. That C library is a vendoring
/// gate (see `docs/INTEGRATION-GATES.md`); until it is vendored this candidate ships
/// `EnergyVAD`, a plain RMS gate, and reports which implementation is active in
/// diagnostics so nobody mistakes it for the pinned one.
protocol VoiceActivityClassifier: Sendable {
    var identifier: String { get }
    func isVoiced(_ frame: Data) -> Bool
}

/// Substitute classifier: the policy lives in `HidCore.EnergyVoiceDetector` so its floor is a
/// tested product number rather than a constant buried in the AVFoundation layer.
/// It is **not** the pinned WebRTC VAD and must not be presented as such.
struct EnergyVAD: VoiceActivityClassifier {
    private let detector = EnergyVoiceDetector()

    var identifier: String { detector.identifier }

    func isVoiced(_ frame: Data) -> Bool {
        detector.isVoiced(frame)
    }
}

/// Microphone capture: `AVAudioEngine` tap → `AVAudioConverter` → 16 kHz mono PCM16 LE,
/// sliced into exactly 640-byte (20 ms) frames, gated by `VADGate`.
///
/// Threading: the tap fires on a realtime audio thread, so nothing here touches the main
/// actor and nothing allocates per sample beyond the frame buffer. `FrameAssembler` is the
/// only mutable state and it is lock-protected.
@MainActor
final class AudioCapture: AudioCapturing {

    private let engine = AVAudioEngine()
    private let classifier: VoiceActivityClassifier = EnergyVAD()
    private var gate = VADGate()
    private var onFrame: (@Sendable (Data) -> Void)?
    private var onVoicedFrame: (@Sendable () -> Void)?
    private var onEnd: (@Sendable (EndReason) async -> Void)?
    private var running = false
    /// The last `preRollFrames` slices, so `.opened` can upload the speech that opened the gate.
    private var recent: [Data] = []

    func start(
        onFrame: @escaping @Sendable (Data) -> Void,
        onVoicedFrame: @escaping @Sendable () -> Void,
        onEnd: @escaping @Sendable (EndReason) async -> Void
    ) throws {
        guard !running else { return }
        self.onFrame = onFrame
        self.onVoicedFrame = onVoicedFrame
        self.onEnd = onEnd
        gate = VADGate()
        recent.removeAll(keepingCapacity: true)

        let session = AVAudioSession.sharedInstance()
        // Half-duplex (D6): record category while capturing, nothing else is playing.
        try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
        try session.setActive(true, options: [])

        guard AVAudioApplication.shared.recordPermission == .granted else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw CaptureError.microphoneDenied
        }

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: Double(VADGate.Config().sampleRateHz),
            channels: 1,
            interleaved: true
        ) else {
            throw CaptureError.audioSessionFailed
        }
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            throw CaptureError.audioSessionFailed
        }

        // Only Sendable values cross into the realtime tap; `self` never does.
        let assemblerLocal = FrameAssembler(frameBytes: VADGate.Config().frameBytes)
        let classifierLocal = classifier
        let emitQueue = DispatchQueue(label: "com.hid.translator.frames", qos: .userInitiated)
        let onSlice: @Sendable (Data, Bool) -> Void = { [weak self] slice, voiced in
            Task { @MainActor in
                self?.consume(slice, isVoiced: voiced)
            }
        }
        // The block must be **explicitly `@Sendable`**. Declared as a plain closure inside this
        // `@MainActor` type it inherits main-actor isolation, and AVFoundation calls it on its own
        // `RealtimeMessenger` queue: Swift 6 then traps on the first buffer with
        // `_dispatch_assert_queue_fail` / SIGTRAP. That is what killed the first 1.1 (7) turns.
        let converterBox = ConverterBox(converter: converter, format: outputFormat)
        let tapBlock: @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void = { buffer, _ in
            guard let frame = convertTapBuffer(buffer, using: converterBox) else { return }
            assemblerLocal.append(frame) { slice in
                let voiced = classifierLocal.isVoiced(slice)
                emitQueue.async { onSlice(slice, voiced) }
            }
        }

        input.installTap(onBus: 0, bufferSize: 1_600, format: inputFormat, block: tapBlock)

        engine.prepare()
        try engine.start()
        running = true
    }

    func stop() {
        guard running else { return }
        running = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        gate.close()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func consume(_ frame: Data, isVoiced voiced: Bool) {
        // The gate promises that `.opened` also uploads its pre-roll ("200 ms ring buffer armed
        // at Start"); until 1.1 (10) the app dropped the pre-roll frames, so the first ~200 ms of
        // every sentence never reached the recogniser. Measured cost on the repo's own Hungarian
        // fixture: WER 0.12 → 0.25 when the first 200 ms are removed.
        let earlier = recent
        recent.append(frame)
        let keep = gate.config.preRollFrames
        if recent.count > keep { recent.removeFirst(recent.count - keep) }

        switch gate.consume(frameIsVoiced: voiced) {
        case .buffering, .ignoring:
            break
        case .opened(let preRollFrames):
            // The gate emitted its pre-roll with this frame; upload those frames first so the
            // recogniser sees the start of the sentence (the whole point of the ring buffer).
            for earlierFrame in earlier.suffix(preRollFrames) { onFrame?(earlierFrame) }
            // This frame is the one that satisfied the 3-of-5 (60 ms) debounce: it is the first
            // unit of speech the broker will decode, so it is the first unit of client truth.
            if voiced { onVoicedFrame?() }
            onFrame?(frame)
        case .sending:
            if voiced { onVoicedFrame?() }
            onFrame?(frame)
        case .ended(let reason):
            stop()
            if let onEnd { Task { await onEnd(reason) } }
        case .capped:
            stop()
            if let onEnd { Task { await onEnd(.stop) } }
        case .discarded:
            stop()
            // Nothing was ever sent: the machine returns to Ready with no card.
            if let onEnd { Task { await onEnd(.stop) } }
        }
    }

}

/// Carries the converter and its target format into the realtime tap.
///
/// `AVAudioConverter` and `AVAudioFormat` are not `Sendable`, but the tap block must be
/// `@Sendable` (see `AudioCapture.start`). The box is the honest statement of the ownership that
/// already exists: only the tap thread ever touches either object.
final class ConverterBox: @unchecked Sendable {
    let converter: AVAudioConverter
    let format: AVAudioFormat

    init(converter: AVAudioConverter, format: AVAudioFormat) {
        self.converter = converter
        self.format = format
    }
}

/// Convert one tap buffer to 16 kHz mono PCM16 LE.
///
/// File scope on purpose: a static member of the `@MainActor` capture class would inherit that
/// isolation, and calling it from the audio thread traps.
func convertTapBuffer(_ buffer: AVAudioPCMBuffer, using box: ConverterBox) -> Data? {
    let format = box.format
    let ratio = format.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
    guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }

    var supplied = false
    var error: NSError?
    let status = box.converter.convert(to: output, error: &error) { _, statusPointer in
        if supplied {
            statusPointer.pointee = .noDataNow
            return nil
        }
        supplied = true
        statusPointer.pointee = .haveData
        return buffer
    }
    guard status == .haveData || status == .inputRanDry, error == nil else { return nil }
    guard let channel = output.int16ChannelData?[0] else { return nil }
    return Data(bytes: channel, count: Int(output.frameLength) * MemoryLayout<Int16>.size)
}

/// Accumulates arbitrary byte counts into exact 640-byte frames. Lock-protected because it
/// is fed from the audio thread.
final class FrameAssembler: @unchecked Sendable {
    private let frameBytes: Int
    private var buffer = Data()
    private let lock = NSLock()

    init(frameBytes: Int) {
        self.frameBytes = frameBytes
    }

    func append(_ data: Data, emit: (Data) -> Void) {
        lock.lock()
        buffer.append(data)
        var frames: [Data] = []
        while buffer.count >= frameBytes {
            let frame = buffer.prefix(frameBytes)
            frames.append(Data(frame))
            buffer.removeFirst(frameBytes)
        }
        lock.unlock()
        for frame in frames { emit(frame) }
    }
}

/// `AVAudioSession`-backed permission source. Never guesses: an ungranted permission is
/// reported as `undetermined` until iOS answers.
struct AVMicrophonePermission: MicrophonePermissionProviding {
    var current: MicPermission {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .undetermined
        @unknown default: .undetermined
        }
    }

    func request() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
