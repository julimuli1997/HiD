import Foundation

/// The **ordinary** preferences that survive process death — and nothing else.
///
/// This type is the whole durable settings surface: a closed key set (`allowedKeys`), written as one
/// small JSON object. It exists so that "what may reach the disk" is a property of the model rather
/// than of a view. It deliberately *cannot* represent:
///
/// * conversation content — there is no turn, no transcript, no source or target text;
/// * upload consent — `ConsentState` is session authority, and a file cannot grant it;
/// * the broker credential or origin — those live in the one device-only Keychain item;
/// * any recording, playback or in-flight turn.
///
/// Restoring therefore cannot widen what leaves the device: `autoplay` only decides whether a
/// **finished** card is spoken, and that playback is local (no egress, no consent).
public struct DurableSettings: Sendable, Equatable, Codable {
    public static let currentVersion = 1

    /// The closed key set of the file on disk. `SettingsPersistenceTests` asserts that the encoded
    /// payload carries exactly these keys, so adding a field is a deliberate act.
    public static let allowedKeys: Set<String> = ["autoplay", "version"]

    public var version: Int
    /// `D5` / base §10: optional, off by default. It never starts a turn, a capture or an upload.
    public var autoplay: Bool

    public init(version: Int = DurableSettings.currentVersion, autoplay: Bool = false) {
        self.version = version
        self.autoplay = autoplay
    }

    /// Exactly two keys. A foreign key in the payload is ignored by `Codable`, and a missing key
    /// falls back to its default instead of failing the decode — an older or newer file is still a
    /// settings file.
    private enum CodingKeys: String, CodingKey {
        case version, autoplay
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decodeIfPresent(Int.self, forKey: .version)
            ?? DurableSettings.currentVersion
        self.autoplay = try container.decodeIfPresent(Bool.self, forKey: .autoplay) ?? false
    }
}

/// Content-free store failure, mirroring `BrokerSetupStoreError`: an OSStatus, never a value.
public enum DurableSettingsStoreError: Error, Equatable, Sendable {
    case unavailable(Int32)
}

/// Where the one settings object lives. The app's implementation is a small JSON file in
/// Application Support (`FileDurableSettingsStore`); tests use an in-memory double.
public protocol DurableSettingsStore: Sendable {
    /// The stored bytes, or `nil` when nothing has been written. Reading never throws: an
    /// unreadable file and an absent one are the same thing here, and the caller decides what to
    /// do about the difference.
    func load() -> Data?
    /// One write. A throw must leave the previous bytes intact (`C5`).
    func save(_ data: Data) throws
    func clear() throws
}

/// What a launch-time read found. Reported to the diagnostics sink (content-free), never rendered.
public enum SettingsRestoreOutcome: String, Sendable, Equatable {
    case absent
    case applied
    case corrupt
}

/// The one place that maps `AppState` ↔ the durable file.
///
/// The app layer performs exactly two of these: `restore` once at launch, and `persist` whenever the
/// reducer asks for it (`Effect.persistSettings`).
public enum SettingsPersistence {

    public static func capture(_ state: AppState) -> DurableSettings {
        DurableSettings(autoplay: state.autoplay)
    }

    /// Sorted keys, so the same preferences always produce the same bytes.
    public static func encode(_ settings: DurableSettings) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(settings)) ?? Data(#"{"autoplay":false,"version":1}"#.utf8)
    }

    /// `nil` when there is nothing to decode. Never throws: a corrupt file must not crash a launch.
    public static func decode(_ data: Data?) -> DurableSettings? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(DurableSettings.self, from: data)
    }

    /// Applies only the ordinary preferences. Nothing else in `AppState` can be reached from here.
    public static func apply(_ settings: DurableSettings, to state: inout AppState) {
        state.autoplay = settings.autoplay
    }

    @discardableResult
    public static func restore(into state: inout AppState,
                               from store: any DurableSettingsStore) -> SettingsRestoreOutcome {
        guard let data = store.load(), !data.isEmpty else { return .absent }
        guard let settings = decode(data) else { return .corrupt }
        apply(settings, to: &state)
        return .applied
    }

    /// `true` when the write landed. A failure leaves the previous file exactly as it was, and the
    /// in-memory preference is *not* rolled back — the switch the owner just flipped keeps its
    /// value for this session, the same way a failed Keychain write keeps `config` unchanged.
    @discardableResult
    public static func persist(_ state: AppState, to store: any DurableSettingsStore) -> Bool {
        do {
            try store.save(encode(capture(state)))
            return true
        } catch {
            return false
        }
    }
}
