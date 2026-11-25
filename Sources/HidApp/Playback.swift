import AVFoundation
import Foundation
import HidCore

/// Playback: local `AVSpeechSynthesizer` first, broker fallback only when no installed voice
/// matches the target locale **exactly** (ADR §3 TTS; client adapter §4 rule 4/6).
///
/// The rule that matters most: never substitute a wrong-language voice. `de-AT` is not
/// `de-DE`, and an `en-*` voice is never used for Hungarian.
@MainActor
final class SpeechPlayer: NSObject, SpeechPlaying, AVSpeechSynthesizerDelegate {

    private let synthesizer = AVSpeechSynthesizer()
    private var prepared: (text: String, locale: String, voice: AVSpeechSynthesisVoice?, fallbackAudio: Data?)?
    private var finishContinuation: CheckedContinuation<Void, Never>?
    private let broker: BrokerSession

    init(broker: BrokerSession = BrokerSession()) {
        self.broker = broker
        super.init()
        synthesizer.delegate = self
    }

    /// Exact-locale voice lookup (TV-14). Returns nil when only a near-miss exists.
    static func exactVoice(for locale: String) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices().first { $0.language == locale }
    }

    func prepare(text: String, locale: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SpeechError.emptyText }

        if let voice = Self.exactVoice(for: locale) {
            prepared = (trimmed, locale, voice, nil)
            return
        }

        // No local voice: broker fallback with the final translated text only.
        let audio = try await broker.synthesize(text: trimmed, locale: locale)
        prepared = (trimmed, locale, nil, audio)
    }

    func play() async throws {
        guard let prepared else { throw SpeechError.notPrepared }
        let session = AVAudioSession.sharedInstance()
        // Half-duplex (D6): playback category, mic disarmed by the caller.
        try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try session.setActive(true, options: [])

        if let voice = prepared.voice {
            let utterance = AVSpeechUtterance(string: prepared.text)
            utterance.voice = voice
            synthesizer.speak(utterance)
            await withCheckedContinuation { continuation in
                finishContinuation = continuation
            }
            return
        }

        guard let audio = prepared.fallbackAudio else { throw SpeechError.notPrepared }
        try await playPCM(audio, sampleRate: 16_000)
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        prepared = nil
        resumeFinishIfNeeded()
    }

    private func resumeFinishIfNeeded() {
        finishContinuation?.resume()
        finishContinuation = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func playPCM(_ data: Data, sampleRate: Double) async throws {
        let player = try AVAudioPlayer(data: Self.wavContainer(pcm: data, sampleRate: sampleRate))
        player.play()
        try await Task.sleep(for: .milliseconds(Int(Double(data.count) / (sampleRate * 2) * 1_000)))
    }

    /// Wraps raw 16 kHz mono PCM16 LE in a WAV container so `AVAudioPlayer` can play it.
    static func wavContainer(pcm: Data, sampleRate: Double) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let byteRate = UInt32(sampleRate) * 2
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + pcm.count))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(sampleRate))
        append(byteRate)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(pcm.count))
        data.append(pcm)
        return data
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.resumeFinishIfNeeded() }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.resumeFinishIfNeeded() }
    }
}

enum SpeechError: Error {
    case emptyText
    case notPrepared
    case noVoiceForLocale
    case synthesisFailed
}
