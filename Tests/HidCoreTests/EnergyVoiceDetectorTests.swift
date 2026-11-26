import XCTest
@testable import HidCore

/// The substitute voice detector. The spec pins WebRTC VAD (mode 2); until that C library is
/// vendored (`INTEGRATION-GATES`), this energy gate is what runs — so its threshold is the thing
/// that decides whether a normal conversation disturbs a turn at all.
///
/// Measured on `your-phone` (2026-11-26): with the old 0.015 RMS floor (≈ −36 dBFS) a turn only
/// registered speech when the phone was held right to the mouth; at arm's length nothing was
/// voiced, the gate never opened and the broker answered `pcm.empty` / `asr.no_speech`.
final class EnergyVoiceDetectorTests: XCTestCase {

    /// 20 ms of 16 kHz mono PCM16 LE at a given peak amplitude.
    private func frame(amplitude: Float, samples: Int = 320) -> Data {
        let clamped = max(-1, min(1, amplitude))
        let value = Int16(clamped * Float(Int16.max))
        var data = Data(capacity: samples * 2)
        for _ in 0..<samples {
            data.append(UInt8(truncatingIfNeeded: value))
            data.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        return data
    }

    // MARK: - Loudness scale

    func testSilenceIsNotVoiced() {
        let detector = EnergyVoiceDetector()
        let silence = frame(amplitude: 0)
        XCTAssertEqual(detector.rms(of: silence), 0, accuracy: 0.0001)
        XCTAssertFalse(detector.isVoiced(silence))
    }

    /// Speech at arm's length lands around −40 dBFS ≈ 0.01 RMS. This is the case that broke.
    func testQuietConversationalSpeechIsVoiced() {
        let detector = EnergyVoiceDetector()
        let quiet = frame(amplitude: 0.01)
        XCTAssertTrue(detector.isVoiced(quiet), "0.01 RMS (≈ −40 dBFS) must register as speech")
    }

    func testLoudSpeechIsVoiced() {
        let detector = EnergyVoiceDetector()
        XCTAssertTrue(detector.isVoiced(frame(amplitude: 0.3)))
    }

    /// Room noise / fan / distant traffic sits around −55 dBFS ≈ 0.002 RMS and must stay quiet,
    /// otherwise every turn opens on noise and the broker gets silence again.
    func testRoomNoiseIsNotVoiced() {
        let detector = EnergyVoiceDetector()
        XCTAssertFalse(detector.isVoiced(frame(amplitude: 0.002)))
    }

    /// The floor itself is a pinned number, so a change to it is a visible decision.
    func testTheFloorSitsBetweenRoomNoiseAndConversationalSpeech() {
        let config = EnergyVoiceDetector.Config()
        XCTAssertGreaterThan(config.rmsFloor, 0.002, "must reject room noise")
        XCTAssertLessThan(config.rmsFloor, 0.01, "must accept conversational speech at arm's length")
    }

    // MARK: - Frame handling

    func testOddByteCountDoesNotCrashAndIgnoresTheTrailingByte() {
        let detector = EnergyVoiceDetector()
        var odd = frame(amplitude: 0.2)
        odd.append(0x7F)
        XCTAssertTrue(detector.isVoiced(odd))
    }

    func testEmptyFrameIsNotVoiced() {
        let detector = EnergyVoiceDetector()
        XCTAssertFalse(detector.isVoiced(Data()))
    }

    /// The frame is little-endian PCM16; decoding must be explicit, not a memory rebind.
    func testDecodesLittleEndianSamples() {
        let detector = EnergyVoiceDetector()
        // 0x00 0x40 = 16384 (half scale), little-endian, repeated.
        let half = Data([0x00, 0x40, 0x00, 0x40])
        XCTAssertEqual(detector.rms(of: half), 0.5, accuracy: 0.001)
    }

    func testNegativeSamplesUseTheFullScale() {
        let detector = EnergyVoiceDetector()
        // 0x00 0x80 = Int16.min, i.e. −1.0 full scale.
        let negative = Data([0x00, 0x80, 0x00, 0x80])
        XCTAssertEqual(detector.rms(of: negative), 1.0, accuracy: 0.001)
    }

    func testTheIdentifierStillSaysItIsASubstitute() {
        XCTAssertEqual(EnergyVoiceDetector().identifier, "energy-rms-substitute",
                       "it is not the pinned WebRTC VAD and must never be labelled as it")
    }
}
