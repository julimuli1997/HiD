import XCTest
@testable import HidCore

/// The bearer-token path (owner override of 2026-11-24, ADR §11): what the app accepts as a
/// credential, where it lives, and — most importantly — that an absent, unusable or refused
/// credential fails closed instead of producing an unauthenticated request.
final class BrokerAuthTests: XCTestCase {

    // MARK: token shape

    private let hex64 = String(repeating: "0123456789abcdef", count: 4)

    func testAcceptsOpaqueTokenShapes() {
        let candidates = [
            hex64,                                                     // 64 hex
            "sv1.eyJraWQiOiJhYmMiLCJleHAiOjE3MDAwMDAwMDB9",            // base64url-ish
            "0123456789abcdef01234567",                                // exactly the minimum, 24
            String(repeating: "a", count: 512),                        // exactly the maximum
            "A1b2-C3d4_E5f6.G7h8~I9j0-K1l2M3n4O5p6"                    // mixed punctuation
        ]
        for candidate in candidates {
            switch BrokerTokenRules.parse(candidate) {
            case .success(let token):
                XCTAssertEqual(token.secretValue, candidate)
            case .failure(let reason):
                XCTFail("rejected a valid token shape: \(reason) for \(candidate.count) chars")
            }
        }
    }

    func testRejectsToShortAndTooLongTokens() {
        XCTAssertEqual(BrokerTokenRules.parse("short-token-1234"), .failure(.tooShort))
        XCTAssertEqual(
            BrokerTokenRules.parse(String(repeating: "z", count: BrokerTokenRules.maximumLength + 1)),
            .failure(.tooLong)
        )
    }

    func testRejectsEmptyAndWhitespaceOnlyTokens() {
        XCTAssertEqual(BrokerTokenRules.parse(""), .failure(.empty))
        XCTAssertEqual(BrokerTokenRules.parse("   \n\t "), .failure(.empty))
    }

    func testRejectsInteriorWhitespaceAndABearerPrefix() {
        XCTAssertEqual(
            BrokerTokenRules.parse("abc def ghi jkl mno pqr stu"),
            .failure(.containsWhitespace)
        )
        // Pasting the header form is a mistake, not something to normalise away.
        XCTAssertEqual(
            BrokerTokenRules.parse("Bearer \(hex64)"),
            .failure(.containsWhitespace)
        )
    }

    func testRejectsNonASCIIAndControlCharacters() {
        XCTAssertEqual(
            BrokerTokenRules.parse("tökén-tökén-tökén-tökén-töken"),
            .failure(.containsNonASCII)
        )
        XCTAssertEqual(
            BrokerTokenRules.parse("abc\u{0007}0123456789abcdefghij"),
            .failure(.containsControlCharacter)
        )
    }

    func testTrimsSurroundingWhitespaceOnly() {
        guard case .success(let token) = BrokerTokenRules.parse("\n  \(hex64)\n") else {
            return XCTFail("surrounding whitespace must be trimmed")
        }
        XCTAssertEqual(token.secretValue, hex64)
    }

    // MARK: the value cannot leak by accident

    func testDescriptionAndDebugDescriptionAreRedacted() throws {
        let token = try XCTUnwrap(BrokerTokenRules.parse(hex64).get())
        for rendered in ["\(token)", String(describing: token), String(reflecting: token)] {
            XCTAssertFalse(rendered.contains(hex64), "a token reached a description")
            XCTAssertTrue(rendered.lowercased().contains("redacted"))
        }
    }

    func testAuthorizationValueUsesTheBearerSchemeAndTheRawValue() throws {
        let token = try XCTUnwrap(BrokerTokenRules.parse(hex64).get())
        XCTAssertEqual(BrokerTokenRules.authorizationValue(for: token), "Bearer \(hex64)")
    }

    func testNoDiagnosticsFieldCanCarryACredential() {
        let names = Set(DiagnosticEvent.Field.allCases.map(\.rawValue))
        for forbidden in ["token", "secret", "authorization", "credential", "password", "value"] {
            XCTAssertFalse(names.contains(forbidden), "DiagnosticEvent.Field gained \(forbidden)")
        }
        let rendered = DiagnosticEvent(name: .authToken, [.disposition: "absent"]).rendered()
        XCTAssertEqual(rendered, "event=auth.token disposition=absent")
    }

    // MARK: fail closed

    func testAbsentTokenFailsClosed() {
        let provider = StaticBrokerTokenProvider(store: InMemoryTokenStore())
        XCTAssertFalse(provider.isProvisioned())
        XCTAssertThrowsError(try provider.token()) { error in
            XCTAssertEqual(error as? BrokerTokenError, .absent)
        }
    }

    func testStoreFailureIsReportedNotSwallowed() {
        let provider = StaticBrokerTokenProvider(store: InMemoryTokenStore(failure: .storeUnavailable(-25308)))
        XCTAssertFalse(provider.isProvisioned())
        XCTAssertThrowsError(try provider.token()) { error in
            XCTAssertEqual(error as? BrokerTokenError, .storeUnavailable(-25308))
        }
    }

    func testProvisionedTokenIsReturnedUnchanged() throws {
        let store = InMemoryTokenStore()
        let token = try XCTUnwrap(BrokerTokenRules.parse(hex64).get())
        try store.write(token)
        let provider = StaticBrokerTokenProvider(store: store)
        XCTAssertTrue(provider.isProvisioned())
        XCTAssertEqual(try provider.token(), token)
    }

    func testClearingTheStoreRemovesTheCredential() throws {
        let store = InMemoryTokenStore()
        try store.write(try XCTUnwrap(BrokerTokenRules.parse(hex64).get()))
        try store.clear()
        XCTAssertNil(try store.read())
    }

    func testARefusedCredentialStopsTheSessionInsteadOfRetrying() {
        // The recovery table has no re-authentication branch left: every auth code degrades to
        // "no cloud for this session", which is what "no silent retry" means in practice.
        let authCodes: [ErrorCode] = [
            .authUnauthorized, .authTokenInvalid, .authTokenExpired, .authScopeDenied,
            .authAttestInvalid, .authAttestCounterReplay, .authAttestUnavailable,
            .authChallengeInvalid, .authChallengeExpired, .authStoreUnavailable
        ]
        for code in authCodes {
            XCTAssertEqual(
                RecoveryMap.recovery(for: code),
                .localModeForSession,
                "\(code.rawValue) must stop cloud use, not re-authenticate"
            )
        }
    }

    // MARK: origin rules

    func testAcceptsAHttpsOrigin() {
        XCTAssertEqual(
            BrokerOriginRules.parse("https://speech.example.eu").map(\.absoluteString),
            .success("https://speech.example.eu")
        )
        XCTAssertEqual(
            BrokerOriginRules.parse("  https://speech.example.eu:8443/  ").map(\.absoluteString),
            .success("https://speech.example.eu:8443")
        )
    }

    func testRejectsEverythingThatIsNotABareHttpsOrigin() {
        XCTAssertEqual(BrokerOriginRules.parse(""), .failure(.empty))
        XCTAssertEqual(BrokerOriginRules.parse("http://speech.example.eu"), .failure(.notHTTPS))
        XCTAssertEqual(
            BrokerOriginRules.parse("https://speech-broker.not-provisioned.invalid"),
            .failure(.placeholder)
        )
        XCTAssertEqual(
            BrokerOriginRules.parse("https://user:pass@speech.example.eu"),
            .failure(.hasUserInfo)
        )
        XCTAssertEqual(
            BrokerOriginRules.parse("https://speech.example.eu/?a=1"),
            .failure(.hasQueryOrFragment)
        )
        XCTAssertEqual(
            BrokerOriginRules.parse("https://speech.example.eu/v1"),
            .failure(.hasPath)
        )
        XCTAssertEqual(BrokerOriginRules.parse("speech.example.eu"), .failure(.notHTTPS))
    }

    func testOriginStoreRoundTripAndClear() throws {
        let store = InMemoryOriginStore()
        XCTAssertNil(store.read())
        let url = try XCTUnwrap(BrokerOriginRules.parse("https://speech.example.eu").get())
        store.write(url)
        XCTAssertEqual(store.read(), url)
        store.clear()
        XCTAssertNil(store.read())
    }
}

// MARK: - doubles

private final class InMemoryTokenStore: BrokerTokenStore, @unchecked Sendable {

    private let failure: BrokerTokenError?
    private var stored: BrokerToken?

    init(failure: BrokerTokenError? = nil) {
        self.failure = failure
    }

    func read() throws -> BrokerToken? {
        if let failure { throw failure }
        return stored
    }

    func write(_ token: BrokerToken) throws {
        if let failure { throw failure }
        stored = token
    }

    func clear() throws {
        if let failure { throw failure }
        stored = nil
    }
}

private final class InMemoryOriginStore: BrokerOriginStore, @unchecked Sendable {

    private var stored: URL?

    func read() -> URL? { stored }

    func write(_ url: URL) { stored = url }

    func clear() { stored = nil }
}
