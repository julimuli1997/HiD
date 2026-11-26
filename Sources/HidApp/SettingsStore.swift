import Foundation
import HidCore

/// The durable ordinary settings: **one** small JSON file in Application Support.
///
/// Why a file and not `UserDefaults`: `UserDefaults` is the same keyspace the token path is
/// forbidden to touch, and `tools/check_app_static.py` keeps it at zero hits in `Sources` so that a
/// future credential write cannot hide there. A file with a name of its own is unambiguous, it can
/// be written atomically (`.atomic` = write-then-rename, which is the `C5` promise), and it holds
/// nothing but `DurableSettings` — a closed key set with no content, no consent and no credential.
///
/// The directory is created on first use; a failure to create it is not fatal, because `load()`
/// then reports "absent" and `save()` reports a content-free `unavailable`.
struct FileDurableSettingsStore: DurableSettingsStore {

    static let fileName = "settings.json"
    static let directoryName = "Hid"

    private let url: URL

    init(fileName: String = FileDurableSettingsStore.fileName) {
        let manager = FileManager.default
        let base = (try? manager.url(for: .applicationSupportDirectory,
                                     in: .userDomainMask,
                                     appropriateFor: nil,
                                     create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let directory = base.appendingPathComponent(FileDurableSettingsStore.directoryName,
                                                   isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        self.url = directory.appendingPathComponent(fileName, isDirectory: false)
    }

    /// `nil` for "nothing stored", "not readable yet" and "gone" alike — `SettingsPersistence`
    /// decides what each of those means for the state, and none of them may crash a launch.
    func load() -> Data? {
        try? Data(contentsOf: url)
    }

    func save(_ data: Data) throws {
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw DurableSettingsStoreError.unavailable(Int32((error as NSError).code))
        }
    }

    func clear() throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw DurableSettingsStoreError.unavailable(Int32((error as NSError).code))
        }
    }
}
