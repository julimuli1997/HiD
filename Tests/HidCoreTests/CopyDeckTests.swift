import XCTest
@testable import HidCore

/// Spec §17 copy deck, §17.4 forbidden strings, and the B1–B6/G1/G2 registry.
final class CopyDeckTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: coverage

    func testEverySpecDefinedKeyResolvesInAllThreeChromeLanguages() {
        for key in CopyKey.allCases where key.isDefinedBySpec {
            for language in UILanguage.allCases {
                let entry = CopyDeck.resolve(key, language: language)
                XCTAssertFalse(entry.text.isEmpty, "\(key.rawValue) missing in \(language.rawValue)")
                XCTAssertFalse(entry.isProvisional, "\(key.rawValue) is spec copy, not provisional")
            }
        }
    }

    func testGapKeysAreMarkedProvisionalAndNeverClaimedAsSpecCopy() {
        let gapKeys: [CopyKey] = [.cardCancelledByUser, .cardNothingHeard]
        for key in gapKeys {
            XCTAssertFalse(key.isDefinedBySpec, "\(key.rawValue) has no approved spec string")
            let entry = CopyDeck.resolve(key, language: .english)
            XCTAssertTrue(entry.isProvisional, "\(key.rawValue) must be flagged as provisional")
            XCTAssertNotNil(entry.gap, "\(key.rawValue) must name its gap")
        }
    }

    // MARK: exact strings from §17

    func testDockAndStatusStringsMatchTheSpec() {
        XCTAssertEqual(CopyDeck.resolve(.dockStop, language: .hungarian).text, "Stop")
        XCTAssertEqual(CopyDeck.resolve(.dockListening, language: .hungarian).text, "Hallgatom")
        XCTAssertEqual(CopyDeck.resolve(.dockListening, language: .german).text, "Ich höre zu")
        XCTAssertEqual(CopyDeck.resolve(.cardTranslating, language: .hungarian).text, "Fordítás…")
        XCTAssertEqual(CopyDeck.resolve(.cardTranslating, language: .german).text, "Wird übersetzt…")
        XCTAssertEqual(CopyDeck.resolve(.cardStillTranslating, language: .german).text, "Wird noch übersetzt…")
    }

    func testReasonStringsAreExactlyTheThreePlusOne() {
        XCTAssertEqual(CopyDeck.resolve(.errorNoConnection, language: .english).text, "No connection")
        XCTAssertEqual(CopyDeck.resolve(.errorNoConnection, language: .hungarian).text, "Nincs kapcsolat")
        XCTAssertEqual(CopyDeck.resolve(.errorNoConnection, language: .german).text, "Keine Verbindung")
        XCTAssertEqual(CopyDeck.resolve(.errorServiceUnavailable, language: .english).text, "Service unavailable")
        XCTAssertEqual(CopyDeck.resolve(.errorTimeout, language: .hungarian).text, "A szolgáltatás túl sokáig tartott")
        XCTAssertEqual(CopyDeck.resolve(.errorCouldNotProcess, language: .german).text, "Diese Aufnahme konnte nicht verarbeitet werden")
    }

    /// D9: the endonyms never translate, in any chrome language.
    func testEndonymsNeverTranslate() {
        for language in UILanguage.allCases {
            XCTAssertEqual(CopyDeck.resolve(.dockSpeakerA, language: language).text, "Magyar")
            XCTAssertEqual(CopyDeck.resolve(.dockSpeakerB, language: language).text, "Deutsch")
        }
        XCTAssertEqual(Language.hungarian.endonym, "Magyar")
        XCTAssertEqual(Language.german.endonym, "Deutsch")
    }

    /// §11.4: the clear body is bilingual by design (HU then DE), not chrome-localised.
    func testClearConfirmationBodyIsBilingual() {
        let body = CopyDeck.resolve(.clearConfirmationBody, language: .english)
        XCTAssertTrue(body.isBilingual)
        XCTAssertTrue(body.text.contains("Minden beszélgetés törlődik erről a telefonról."))
        XCTAssertTrue(body.text.contains("Alle Übersetzungen werden von diesem Telefon gelöscht."))
    }

    // MARK: §17.4 forbidden strings

    func testNoCopyImpliesDetectionOrAnEstimate() {
        let forbidden = [
            "detect", "Detect", "erkannt", "felismer", "auto-detect", "Auto-detect",
            "recognised", "recognized", "%", "almost there", "about 3 seconds",
            "never leaves your device", "works everywhere"
        ]
        for key in CopyKey.allCases {
            for language in UILanguage.allCases {
                let text = CopyDeck.resolve(key, language: language).text
                for needle in forbidden {
                    XCTAssertFalse(text.contains(needle),
                                   "\(key.rawValue)/\(language.rawValue) contains forbidden \"\(needle)\": \(text)")
                }
            }
        }
    }

    /// The one legitimate "offline" claim is qualified and gated on the capability flag.
    func testOfflineClaimsAreQualified() {
        let english = CopyKey.allCases
            .map { CopyDeck.resolve($0, language: .english).text }
            .joined(separator: " ")
        if english.lowercased().contains("offline") {
            XCTAssertTrue(english.contains("offline · text only") || english.contains("works offline")
                          || english.contains("needs an internet connection")
                          || english.contains("needs a connection"),
                          "an offline claim must be qualified")
        }
    }

    // MARK: spec-gap registry

    func testEveryGapIsDocumentedInSpecGapsMarkdown() throws {
        let url = Self.repoRoot.appendingPathComponent("docs/SPEC-GAPS.md")
        let markdown = try String(contentsOf: url, encoding: .utf8)
        for gap in SpecGapID.allCases {
            XCTAssertTrue(markdown.contains(gap.rawValue),
                          "docs/SPEC-GAPS.md does not document \(gap.rawValue)")
            XCTAssertTrue(markdown.contains(gap.upstreamCard),
                          "docs/SPEC-GAPS.md does not name the upstream owner of \(gap.rawValue)")
        }
    }

    // MARK: diagnostics

    func testDiagnosticsNeverCarryContent() throws {
        let h = Harness()
        let id = try h.startTurn(.a)
        h.send(.partial("Jó napot! Hogyan jutok a főpályaudvarra?"))
        h.send(.stopTapped)
        h.send(.asrFinal(turnID: id, text: "Jó napot! Hogyan jutok a főpályaudvarra?"))
        let effects = h.send(.translationSucceeded(turnID: id, text: "Guten Tag! Wie komme ich zum Hauptbahnhof?"))

        let transcript = "Jó napot"
        let translation = "Guten Tag! Wie komme"
        for effect in h.effects {
            guard case .diagnostic(let event) = effect else { continue }
            let line = event.rendered()
            XCTAssertFalse(line.contains(transcript), "diagnostics leaked the source text: \(line)")
            XCTAssertFalse(line.contains(translation), "diagnostics leaked the translation: \(line)")
        }
        XCTAssertTrue(effects.contains { if case .announce = $0 { return true } else { return false } },
                      "the payload reaches the user through the announcement, not through logs")
    }

    func testDiagnosticRenderingDropsUnsafeValues() {
        let event = DiagnosticEvent(
            name: .turnStart,
            turnID: TurnID(),
            [.disposition: "a whole sentence with spaces", .stage: "asr", .byteCount: 640]
        )
        let line = event.rendered()
        XCTAssertFalse(line.contains("a whole sentence"))
        XCTAssertTrue(line.contains("stage=asr"))
        XCTAssertTrue(line.contains("byteCount=640"))
    }

    func testDiagnosticEventHasNoFreeFormContentField() {
        // Structural guarantee: the allowlist has no transcript/text/audio/token field.
        let forbidden: Set<String> = ["text", "transcript", "audio", "token", "authorization", "challenge", "target"]
        for field in DiagnosticEvent.Field.allCases {
            XCTAssertFalse(forbidden.contains(field.rawValue), "\(field.rawValue) must not be loggable")
        }
    }
}
