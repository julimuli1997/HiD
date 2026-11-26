import XCTest
@testable import HidCore

/// The broker item across a relaunch, and the difference between *nothing stored* and *could not
/// read*.
///
/// The owner reported that Settings do not survive close/reopen. `autoplay` had no store at all
/// (`SettingsPersistenceTests`); the broker item does live in the device-only Keychain, so the
/// question here is whether a fresh process finds it — and what the UI is allowed to conclude when
/// the read *fails*. The shipped `hasStoredItem()` collapsed every throw into "no item", which
/// rewrites a good configuration to `Not set up` with an empty address.
final class BrokerRestartTests: XCTestCase {

    /// The Keychain's durable half: the bytes outlive every `BrokerSetupService` instance.
    private final class DurableStore: BrokerSetupStore, @unchecked Sendable {
        var credential: BrokerCredential?
        var readFailure: BrokerSetupStoreError?
        private(set) var writes = 0

        func read() throws -> BrokerCredential? {
            if let readFailure { throw readFailure }
            return credential
        }

        func write(_ credential: BrokerCredential) throws {
            writes += 1
            self.credential = credential
        }

        func clear() throws { credential = nil }
    }

    private let origin = "your-host.tailnet.ts.net"
    private let token = String(repeating: "k", count: 48)

    // MARK: - 1. a saved item is found by a fresh process

    func testASavedItemIsFoundByAFreshServiceInstance() {
        let store = DurableStore()
        let first = BrokerSetupService(store: store)      // process 1
        XCTAssertEqual(first.save(address: origin, tokenField: token), .saved)

        let second = BrokerSetupService(store: store)     // process 2: no shared memory
        XCTAssertTrue(second.hasStoredItem(), "the item survives process death")
        XCTAssertEqual(second.storedOrigin()?.absoluteString, "https://\(origin)",
                       "the address is shown again on re-entry — it is not a secret")
        XCTAssertEqual(second.storedToken()?.secretValue, token,
                       "the runtime request path still finds the token")
    }

    func testTheStoredTokenIsNeverPrintable() {
        let store = DurableStore()
        _ = BrokerSetupService(store: store).save(address: origin, tokenField: token)
        let service = BrokerSetupService(store: store)
        guard let credential = service.storedCredential() else {
            return XCTFail("the saved item must be readable")
        }
        XCTAssertEqual(String(describing: credential), "BrokerCredential(redacted)")
        XCTAssertEqual(String(describing: credential.token), "BrokerToken(redacted)")
        XCTAssertFalse(String(describing: credential).contains(token))
        XCTAssertFalse(String(reflecting: credential).contains(token))
    }

    /// An empty token field keeps the stored token (§2.3) — the field is write-only *by design*, so
    /// "it looks empty" is not evidence that the credential vanished.
    func testAnEmptyTokenFieldReplacesOnlyTheAddressAndKeepsTheStoredToken() {
        let store = DurableStore()
        let service = BrokerSetupService(store: store)
        _ = service.save(address: origin, tokenField: token)
        XCTAssertEqual(service.save(address: "broker.example.net", tokenField: "   "), .saved)
        XCTAssertEqual(service.storedOrigin()?.absoluteString, "https://broker.example.net")
        XCTAssertEqual(service.storedToken()?.secretValue, token)
        XCTAssertEqual(store.writes, 2, "one atomic write per save, never a delete-then-add pair")
    }

    // MARK: - 2. "could not read" is not "nothing stored"

    func testTheReadStateDistinguishesAbsentFromPresentFromUnreadable() {
        let store = DurableStore()
        let service = BrokerSetupService(store: store)
        XCTAssertEqual(service.readState(), .absent)

        _ = service.save(address: origin, tokenField: token)
        XCTAssertEqual(service.readState(), .present)

        store.readFailure = .unavailable(-34_018)   // errSecInteractionNotAllowed
        XCTAssertEqual(service.readState(), .unreadable(.unavailable(-34_018)),
                       "a failed read must be reported as such, not as an empty install")
        XCTAssertFalse(service.hasStoredItem(),
                       "and `hasStoredItem()` stays a statement about knowledge, not hope")

        store.readFailure = .corrupt
        XCTAssertEqual(service.readState(), .unreadable(.corrupt))
    }

    /// `C5` for a *write* already holds in `BrokerCredentialItemTests`; this is the same promise
    /// seen from a fresh process after a failed replacement.
    func testAFailedReplacementLeavesThePreviousItemAfterARestart() {
        let store = DurableStore()
        let service = BrokerSetupService(store: store)
        _ = service.save(address: origin, tokenField: token)

        let failing = FailingWriteStore(inner: store)
        let outcome = BrokerSetupService(store: failing)
            .save(address: "other.example.net", tokenField: String(repeating: "z", count: 40))
        XCTAssertEqual(outcome, .storageFailed)

        let restarted = BrokerSetupService(store: store)
        XCTAssertEqual(restarted.storedOrigin()?.absoluteString, "https://\(origin)")
        XCTAssertEqual(restarted.storedToken()?.secretValue, token)
    }

    private struct FailingWriteStore: BrokerSetupStore {
        let inner: DurableStore
        func read() throws -> BrokerCredential? { try inner.read() }
        func write(_ credential: BrokerCredential) throws {
            throw BrokerSetupStoreError.unavailable(-34_018)
        }
        func clear() throws { try inner.clear() }
    }
}
