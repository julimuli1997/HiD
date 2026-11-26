import Foundation

/// The substitute voice detector that ships until WebRTC VAD is vendored.
///
/// ADR §2/§10 pin **WebRTC VAD, aggressiveness mode 2**; that C library is an integration gate
/// (`docs/INTEGRATION-GATES.md`). Until it lands, this energy gate decides every frame, so its
/// floor is a product-relevant number, not an implementation detail — which is why it lives in
/// `HidCore` with tests instead of inside the AVFoundation layer.
///
/// Measured on the device (2026-11-26): a floor of 0.015 RMS (≈ −36 dBFS) only registered speech
/// held right to the mouth. At conversational distance nothing was voiced, the client gate never
/// opened, no PCM was uploaded and every turn ended `asr.no_speech` — three defects burned before
/// the real cause was visible. `0.004` (≈ −48 dBFS) sits between room noise (≈ −55 dBFS) and
/// speech at arm's length (≈ −40 dBFS).
public struct EnergyVoiceDetector: Sendable {

    public struct Config: Sendable, Equatable {
        /// Absolute RMS floor on the ±1.0 full-scale axis (≈ −48 dBFS).
        public var rmsFloor: Float = 0.004

        public init() {}
    }

    public let config: Config

    public init(config: Config = Config()) {
        self.config = config
    }

    /// The substitute is *never* presented as the pinned implementation; diagnostics carry this.
    public var identifier: String { "energy-rms-substitute" }

    /// Root-mean-square of one 20 ms frame of 16 kHz mono PCM16 **little-endian**.
    ///
    /// Decoded byte by byte on purpose: `bindMemory(to: Int16.self)` on `Data`'s storage assumes an
    /// alignment the storage does not guarantee, and the endianness should be explicit rather than
    /// inherited from the host.
    public func rms(of frame: Data) -> Float {
        let sampleCount = frame.count / 2
        guard sampleCount > 0 else { return 0 }

        var sum = 0.0
        frame.withUnsafeBytes { raw in
            for index in 0..<sampleCount {
                let low = UInt16(raw[index * 2])
                let high = UInt16(raw[index * 2 + 1])
                let sample = Int16(bitPattern: low | (high << 8))
                let value = Double(sample) / Double(Int16.max)
                sum += value * value
            }
        }
        return Float((sum / Double(sampleCount)).squareRoot())
    }

    public func isVoiced(_ frame: Data) -> Bool {
        rms(of: frame) > config.rmsFloor
    }
}
