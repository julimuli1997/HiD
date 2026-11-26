import XCTest
@testable import HidCore

/// The local-provider copy decision (`docs/specs/HID-UX-LOCAL-PROVIDER-DELTA-v1.3.md`): with
/// `asr/mt = local:*` and `tts = none` on the deployed broker (ADR-003 §11.1), no shipping string
/// may name a third-party processor, and the first-use rationale may make no processing claim at
/// all (audit `t_73f156fd` QCD-104/QCD-105).
///
/// The deck is generated from the normative documents, so this test reads the *generated table*
/// — what actually ships — rather than the documents it came from.
final class LocalProviderCopyTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()   // HidCoreTests
        .deletingLastPathComponent()   // Tests
        .deletingLastPathComponent()   // repo root

    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    /// Every shipping string, English and paired, as one searchable blob.
    private func shippingCopy() -> String {
        let english = CopyDeckTable.english.values.joined(separator: "\n")
        let paired = CopyDeckTable.paired.values.map { $0.hu + "\n" + $0.de + "\n" }.joined()
        return english + "\n" + paired
    }

    func testNoShippingStringNamesAThirdPartyProcessor() {
        let copy = shippingCopy()
        for banned in ["Azure", "azure", "Microsoft", "Google", "Amazon", "DeepL", "OpenAI"] {
            XCTAssertFalse(copy.contains(banned),
                           "the deck still names a provider that is not in the deployed stack: \(banned)")
        }
    }

    func testTheConsentSheetNamesTheOwnerServerAndTheLocalVoiceInstruction() {
        let processors = CopyDeck.resolve(PairedSet.consentRowProcessors, language: .german).text
        XCTAssertTrue(processors.contains("eigenen Server"), "DE names the owner's own server")
        let processorsHu = CopyDeck.resolve(PairedSet.consentRowProcessors, language: .hungarian).text
        XCTAssertTrue(processorsHu.contains("saját szervere"), "HU names the owner's own server")
        for text in [processors, processorsHu] {
            XCTAssertFalse(text.contains("Azure"), "no processor is named any more")
        }

        let voice = CopyDeck.resolve(PairedSet.consentRowVoice, language: .german).text
        XCTAssertTrue(voice.contains("Stimmen"), "the voice row names the one local place to add a voice")
    }

    func testTheFirstUseRationaleMakesNoProcessingClaim() {
        for language in [UILanguage.hungarian, .german] {
            let body = CopyDeck.resolve(PairedSet.micRationale, language: language).text
            for banned in ["feldolgoz", "verarbeitet", "processed", "Azure", "szolgáltatás", "Dienst"] {
                XCTAssertFalse(body.contains(banned),
                               "the rationale is about the microphone only (\(banned)): \(body)")
            }
            XCTAssertTrue(body.contains("mikrofon") || body.contains("Mikrofon"),
                          "it still explains microphone use")
        }
    }

    /// The consent semantics are untouched by the copy change: microphone permission is still not
    /// upload consent, and no turn starts before consent.
    func testTheConsentFlowStillGatesTheFirstByte() throws {
        let machine = try source("Sources/HidCore/ConversationMachine.swift")
        XCTAssertTrue(machine.contains("case .notAsked:"),
                      "CN0 presents the consent sheet instead of starting a turn")
        XCTAssertTrue(machine.contains("return [.presentConsentSheet]"),
                      "the sheet is the gate, not a banner")
        XCTAssertTrue(machine.contains("case .sheetOpen, .declined, .revoked:"),
                      "no turn while consent is missing, declined or revoked")
        XCTAssertTrue(machine.contains("state.mic == .undetermined"),
                      "§7.1: the rationale precedes the system prompt")

        let sheets = try source("Sources/HidApp/Sheets.swift")
        XCTAssertTrue(sheets.contains("model.send(.rationaleDismissed)"), "Not now still declines")
        XCTAssertFalse(sheets.contains("Don't send"),
                       "SPEC-GAPS g1 stays open: no third button is invented")
    }
}
