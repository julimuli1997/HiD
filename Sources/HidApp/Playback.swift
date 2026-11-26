import AVFoundation
import Foundation
import HidCore

/// Playback: **the installed Apple voice, or text.** There is no broker TTS any more.
///
/// With the local pipeline `/v1/synthesize` answers `422 tts.voice_unavailable`
/// (`SPEECH-V1-LOCAL-DELTA` §4), so this type has exactly one audio source and two outcomes:
/// speak with an exact-locale local voice, or throw `SpeechError.noVoiceForLocale` and let the
/// app keep the translation on screen with the local-voice instructions. It never asks a server
/// for audio, never substitutes a near-miss locale and never falls back to another language —
/// `de-AT` is not `de-DE`, and an `en-*` voice is never used for Hungarian (ADR §3, TV-14).
@MainActor
final class SpeechPlayer: NSObject, SpeechPlaying, AVSpeechSynthesizerDelegate {

    private let synthesizer = AVSpeechSynthesizer()
    private var prepared: (text: String, voice: AVSpeechSynthesisVoice)?
    private var finishContinuation: CheckedContinuation<Void, Never>?

    override init() {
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
        guard let voice = Self.exactVoice(for: locale) else {
            // Reported to the machine as `.voiceUnavailable`: text only, with local
            // instructions. Not a failure, and emphatically not a cloud voice.
            throw SpeechError.noVoiceForLocale
        }
        prepared = (trimmed, voice)
    }

    func play() async throws {
        guard let prepared else { throw SpeechError.notPrepared }
        let session = AVAudioSession.sharedInstance()
        // Half-duplex (D6): playback category, mic disarmed by the caller.
        try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try session.setActive(true, options: [])

        let utterance = AVSpeechUtterance(string: prepared.text)
        utterance.voice = prepared.voice
        synthesizer.speak(utterance)
        await withCheckedContinuation { continuation in
            finishContinuation = continuation
        }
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
    /// No installed voice matches the target locale exactly — render the text instead.
    case noVoiceForLocale
    case synthesisFailed
}
