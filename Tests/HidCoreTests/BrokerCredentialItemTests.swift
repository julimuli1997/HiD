import XCTest
@testable import HidCore

/// `F-1` — `C5`: "one atomic write per save; **a failed write leaves the previous item
/// byte-identical**" (delta §2.3, `T41`; checklist §2.3).
///
/// The shipped store ran `SecItemDelete` and then `SecItemAdd`, so a failed add had already
/// destroyed the stored credential while the inline copy promised `Nothing changed.` These tests
/// drive the same policy through a `SecItem`-level double, because that is the only place the
/// promise can be observed: the real Keychain cannot be asked to fail on a test host.
final class BrokerCredentialItemTests: XCTestCase {

    // MARK: the double

    /// In-memory stand-in for the one generic-password item. It fails one operation on demand and
    /// refuses a duplicate add, exactly like `SecItemAdd` does.
    final class InMemoryItemBackend: BrokerCredentialItemBackend, @unchecked Sendable {
        enum Operation: String, CustomStringConvertible {
            case update, add, copyPayload, delete
            var description: String { rawValue }
        }

        private(set) var stored: Data?
        private(set) var operations: [Operation] = []
        var failing: Set<Operation> = []
        /// When `true`, `update` answers "no such item" — what a real store does for an item the
        /// query cannot see (a different synchronizable flag, for example).
        var updateSeesNoItem = false

        /// Test hooks: a raw payload the platform would not have produced, and a clean operation log.
        func storeRaw(_ data: Data?) { stored = data }
        func resetOperations() { operations.removeAll() }

        func update(payload: Data) throws -> Bool {
            operations.append(.update)
            try failIfNeeded(.update)
            if updateSeesNoItem || stored == nil { return false }
            stored = payload
            return true
        }

        func add(payload: Data) throws {
            operations.append(.add)
            try failIfNeeded(.add)
            // `errSecDuplicateItem`: the platform refuses to create a second item.
            if stored != nil { throw BrokerSetupStoreError.unavailable(-25299) }
            stored = payload
        }

        func copyPayload() throws -> Data? {
            operations.append(.copyPayload)
            try failIfNeeded(.copyPayload)
            return stored
        }

        func delete() throws {
            operations.append(.delete)
            try failIfNeeded(.delete)
            stored = nil
        }

        private func failIfNeeded(_ operation: Operation) throws {
            guard failing.contains(operation) else { return }
            // `errSecInteractionNotAllowed`: the transient failure `C5` is about.
            throw BrokerSetupStoreError.unavailable(-25308)
        }
    }

    // MARK: helpers

    private func credential(host: String, token: String) throws -> BrokerCredential {
        BrokerCredential(origin: try XCTUnwrap(URL(string: "https://\(host)")),
                         token: BrokerToken(unchecked: token))
    }

    private func token(_ character: Character) -> String {
        String(repeating: character, count: 32)
    }

    // MARK: the defect

    /// The reproduction the QC report describes: an item exists, the add is refused, and the
    /// credential must still be there — byte for byte (`C5`).
    func testAFailedAddLeavesTheStoredCredentialByteIdentical() throws {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)
        let first = try credential(host: "broker.example", token: token("a"))
        let second = try credential(host: "other.example", token: token("b"))

        try item.write(first)
        let before = try XCTUnwrap(backend.stored)

        // The update path cannot see the item and the add is refused: this is the exact sequence in
        // which the shipped store had already deleted the credential.
        backend.updateSeesNoItem = true
        backend.failing = [.add]

        XCTAssertThrowsError(try item.write(second)) { error in
            XCTAssertEqual(error as? BrokerSetupStoreError, .unavailable(-25308),
                           "the failure is content-free: an OSStatus, never a value")
        }
        XCTAssertEqual(backend.stored, before, "the previous item is byte-identical")
        XCTAssertEqual(try item.read(), first, "and it is still readable")
    }

    /// A duplicate add is the same guarantee on the platform side: nothing is created, nothing is
    /// destroyed, the old credential stays.
    func testADuplicateAddCannotDestroyTheStoredCredential() throws {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)
        let first = try credential(host: "broker.example", token: token("a"))
        let second = try credential(host: "other.example", token: token("b"))

        try item.write(first)
        backend.updateSeesNoItem = true

        XCTAssertThrowsError(try item.write(second)) { error in
            XCTAssertEqual(error as? BrokerSetupStoreError, .unavailable(-25299))
        }
        XCTAssertEqual(try item.read(), first)
    }

    func testAFailedUpdateLeavesTheStoredCredentialByteIdentical() throws {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)
        let first = try credential(host: "broker.example", token: token("a"))
        let second = try credential(host: "other.example", token: token("b"))

        try item.write(first)
        let before = try XCTUnwrap(backend.stored)

        backend.failing = [.update]
        XCTAssertThrowsError(try item.write(second))
        XCTAssertEqual(backend.stored, before)
        XCTAssertEqual(try item.read(), first)
    }

    /// The structural half of the fix: a save **mutates at most once**, and the delete belongs to
    /// `clear` alone. A save path that deletes first can always lose the item.
    func testASaveIsOneMutatingOperationAndNeverDeletes() throws {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)
        let first = try credential(host: "broker.example", token: token("a"))
        let second = try credential(host: "other.example", token: token("c"))

        try item.write(first)
        XCTAssertEqual(backend.operations, [.update, .add],
                       "no item yet: the update probe finds nothing and mutates nothing, then one add")

        backend.resetOperations()
        try item.write(second)
        XCTAssertEqual(backend.operations, [.update], "item exists: one in-place replacement")
        XCTAssertFalse(backend.operations.contains(.delete), "a save never deletes")
        XCTAssertEqual(try item.read(), second)
    }

    // MARK: the rest of the contract that must not move

    func testThePayloadIsTheVersionedOriginAndToken() throws {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)
        let stored = try credential(host: "broker.example/prefix", token: token("d"))

        try item.write(stored)

        let raw = String(decoding: try XCTUnwrap(backend.stored), as: UTF8.self)
        XCTAssertEqual(raw, "v1\nhttps://broker.example/prefix\n\(token("d"))")
        XCTAssertEqual(try item.read(), stored)

        backend.storeRaw(Data("v2\nhttps://broker.example\n\(token("d"))".utf8))
        XCTAssertThrowsError(try item.read()) { error in
            XCTAssertEqual(error as? BrokerSetupStoreError, .corrupt)
        }
    }

    func testAnAbsentItemIsNilAndClearingTwiceIsNotAFault() throws {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)

        XCTAssertNil(try item.read())
        try item.write(try credential(host: "broker.example", token: token("e")))
        try item.clear()
        XCTAssertNil(try item.read())
        XCTAssertNoThrow(try item.clear(), "removing an absent item is success (errSecItemNotFound)")
    }

    func testAnUnreadableStoreSurfacesAsAnUnavailableStatus() {
        let backend = InMemoryItemBackend()
        let item = BrokerCredentialItem(backend: backend)
        backend.failing = [.copyPayload]

        XCTAssertThrowsError(try item.read()) { error in
            XCTAssertEqual(error as? BrokerSetupStoreError, .unavailable(-25308))
        }
    }

    // MARK: the service sees the same thing

    /// The whole `C5` path, through the object the UI actually talks to: a save that fails reports
    /// `storageFailed` (the inline copy `Couldn't save the settings. Nothing changed.`) and the
    /// credential the owner already had is still stored and still readable.
    func testAFailedSaveReportsStorageFailureAndKeepsTheStoredCredential() throws {
        let backend = InMemoryItemBackend()
        let service = BrokerSetupService(store: BrokerCredentialItem(backend: backend))

        XCTAssertEqual(service.save(address: "https://broker.example", tokenField: token("f")), .saved)
        XCTAssertEqual(service.save(address: "https://other.example", tokenField: ""), .saved,
                       "an empty field keeps the stored token")
        let before = try XCTUnwrap(service.storedCredential())

        backend.updateSeesNoItem = true
        backend.failing = [.add]
        XCTAssertEqual(service.save(address: "https://third.example", tokenField: token("g")),
                       .storageFailed)

        XCTAssertTrue(service.hasStoredItem(), "the item is still there — nothing changed")
        XCTAssertEqual(service.storedCredential(), before)
        XCTAssertEqual(service.storedOrigin()?.absoluteString, "https://other.example")
    }
}
