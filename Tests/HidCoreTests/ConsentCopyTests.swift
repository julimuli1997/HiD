import XCTest
@testable import HidCore

/// Delta 4 of `docs/SPEECH-V1-LOCAL-DELTA.md`: the first-use rationale named a third party
/// ("the translation service") that is no longer involved — the recording is processed by the
/// owner's own server now.
///
/// The sheet is a SwiftUI view in `Sources/HidApp`, which cannot be compiled on this host, so
/// this test reads the shipped source and asserts the sentence and the consent semantics. That
/// is the same technique `CopyDeckTests` uses for `docs/SPEC-GAPS.md`: the text is the contract.
final class ConsentCopyTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // HidCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repo root

    /// Comments are stripped on purpose: the file *discusses* the wording it must not ship.
    /// Concatenated literals are joined (`"a " + "b"`) so a sentence split for line length is
    /// still matched as the single string the sheet actually renders.
    private func rationaleSheet() throws -> String {
        let url = Self.repoRoot.appendingPathComponent("Sources/HidApp/Sheets.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        let uncommented = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        return uncommented.replacingOccurrences(
            of: "\"\\s*\\+\\s*\"",
            with: "",
            options: .regularExpression
        )
    }

    func testTheRationaleNoLongerNamesAnExternalTranslationService() throws {
        let text = try rationaleSheet()
        let stale = [
            "A beszédét a fordítási szolgáltatás dolgozza fel",
            "Ihre Sprache wird vom Übersetzungsdienst verarbeitet",
            "is processed by the translation service",
        ]
        for phrase in stale {
            XCTAssertFalse(text.contains(phrase), "the rationale still claims a third party: \(phrase)")
        }
    }

    func testTheRationaleSaysTheOwnersServerProcessesTheRecording() throws {
        let text = try rationaleSheet()
        XCTAssertTrue(text.contains("saját szervere"), "HU: the owner's own server")
        XCTAssertTrue(text.contains("eigenen Server"), "DE: the owner's own server")
        XCTAssertTrue(text.contains("own server"), "EN chrome names it explicitly")
        // The negation carries the claim: no external translation service is used.
        XCTAssertTrue(text.contains("külső fordítási szolgáltatást nem használ"), "HU negation")
        XCTAssertTrue(text.contains("externer Übersetzungsdienst wird nicht verwendet"), "DE negation")
    }

    /// Everything the delta says must stay, stays: rationale before the system prompt, mic
    /// permission is not consent to upload, no turn without consent, and no invented third button.
    func testTheConsentFlowAndItsTwoButtonsAreUnchanged() throws {
        let text = try rationaleSheet()
        XCTAssertTrue(text.contains("A mikrofon csak akkor kapcsol be"),
                      "mic permission is still not consent to upload")
        XCTAssertTrue(text.contains("Das Mikrofon wird nur aktiv"))
        XCTAssertTrue(text.contains("model.send(.setConsent(.granted))"), "Continue is the consent")
        XCTAssertTrue(text.contains("model.requestSystemPermissionNow()"),
                      "the system prompt still follows the rationale")
        XCTAssertTrue(text.contains("model.send(.rationaleDismissed)"), "Not now still declines")
        XCTAssertFalse(text.contains("Don't send"), "SPEC-GAPS g1 stays open: no third button is invented")
        XCTAssertFalse(text.contains("Local mode"), "SPEC-GAPS g1 stays open: no local-mode surface")
    }

    func testTheSheetStillAsksForConsentBeforeAnyTurn() throws {
        let machine = try String(
            contentsOf: Self.repoRoot.appendingPathComponent("Sources/HidCore/ConversationMachine.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(machine.contains("if state.consent == .declined"),
                      "no turn before consent (ADR §8)")
        XCTAssertTrue(machine.contains("state.mic == .undetermined"),
                      "§7.1: the rationale precedes the system prompt")
    }
}
