import XCTest
@testable import HidCore

/// The closed copy deck: every key resolves, every paired set resolves twice, typography and
/// forbidden-string scope are checked mechanically, and the deck's placeholder rows are an explicit
/// whitelist instead of a blanket `%` ban (delta §10; implementer reading R6).
final class CopyDeckTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The only rows that may carry a positional placeholder. Base §17 already had four of these
    /// (`card.noVoice`, `card.statusLine`, the two language-sheet rows); the delta adds five.
    private static let placeholderKeys: Set<String> = [
        "settings.service.broker.subline.verified",  // Verified %@.
        "a11y.dock.summary.disabled",                // %@. Two talk buttons, disabled.
        "a11y.value.unavailable.reason",             // Unavailable, %@
        "dock.caption.overflow",                     // %1$@ + %2$d more
        "card.noVoice",                              // No voice for %@ on this iPhone
        "card.statusLine",                           // Not translated · %@
        "sheet.pair.speakingNow",                    // Speaking now · %@
        "sheet.pair.waitingFor",                     // Waiting for %@
    ]

    // MARK: coverage

    func testEveryKeyResolvesAndNoneFallsBackToItsOwnName() {
        for key in CopyKey.allCases {
            let entry = CopyDeck.resolve(key)
            XCTAssertFalse(entry.text.isEmpty, "\(key.rawValue) resolved empty")
            XCTAssertNotEqual(entry.text, key.rawValue, "\(key.rawValue) is missing from the table")
            XCTAssertFalse(entry.isProvisional, "\(key.rawValue) must resolve from the deck")
        }
    }

    func testEveryPairedSetResolvesInHungarianThenGerman() {
        for set in PairedSet.allCases {
            XCTAssertTrue(CopyDeck.hasPaired(set), "\(set.rawValue) is missing from the paired table")
            let hu = CopyDeck.resolve(set, language: .hungarian)
            let de = CopyDeck.resolve(set, language: .german)
            XCTAssertFalse(hu.text.isEmpty, "\(set.rawValue).hu empty")
            XCTAssertFalse(de.text.isEmpty, "\(set.rawValue).de empty")
            XCTAssertEqual(hu.speechLocale, "hu-HU")
            XCTAssertEqual(de.speechLocale, "de-DE")
            XCTAssertNotEqual(hu.text, de.text, "\(set.rawValue) would render the same twice")
            XCTAssertTrue(hu.isPairedElement && de.isPairedElement)
        }
    }

    /// Every deck row that carries a placeholder is one of the documented templates, and every
    /// documented template carries one. That is the narrowed rule of R6: the strings are not
    /// reworded to satisfy a test.
    func testPercentSignsExistOnlyInTheDocumentedTemplates() {
        let found = Set(CopyDeckTable.english.filter { $0.value.contains("%") }.keys)
        XCTAssertEqual(found, Self.placeholderKeys)
    }

    // MARK: exact strings from the normative documents

    func testTheDeltaStringsThatCarryPolicyAreByteExact() {
        XCTAssertEqual(CopyDeck.resolve(.infoPlistMicUsage).text,
                       "Híd uses the microphone only while you hold a turn.")
        XCTAssertEqual(CopyDeck.resolve(.privacyStorageTurns).text,
                       "Turns stay in memory for this conversation only, and the app saves nothing. The broker keeps no copy.")
        XCTAssertEqual(CopyDeck.resolve(.dockCaptionBrokerMissing).text, "Not set up")
        XCTAssertEqual(CopyDeck.resolve(.dockCaptionServiceUnavailable).text, "Service unavailable")
        XCTAssertEqual(CopyDeck.resolve(.settingsServiceBrokerSublineSaved).text, "Saved — not verified yet.")
        XCTAssertEqual(CopyDeck.resolve(.settingsServiceBrokerSublineVerified).text, "Verified %@.")
        XCTAssertEqual(CopyDeck.resolve(.bannerServiceUnavailableTitle).text, "The service isn’t available")
        XCTAssertEqual(CopyDeck.resolve(.dockCaptionOverflow).text, "%1$@ + %2$d more")
    }

    /// Base §17's three character-only edits (§10.1) plus the two superseded rows, which must not
    /// exist in the table at all.
    func testSupersededBaseRowsAreGoneAndTheThreeApostropheEditsLanded() {
        XCTAssertNil(CopyDeckTable.english["privacy.storage.body"],
                     "the superseded storage sentence must not ship")
        XCTAssertNil(CopyDeckTable.english["dock.caption.combined"],
                     "combined captions are replaced by the join rule")
        XCTAssertEqual(CopyDeck.resolve(.bannerOfflineTitle).text, "You’re offline")
        XCTAssertEqual(CopyDeck.resolve(.bannerPairTitle).text, "Hungarian ↔ German isn’t available right now")
        XCTAssertEqual(CopyDeck.resolve(.bannerPairBody).text,
                       "The translation service can’t handle this pair at the moment. Nothing was lost.")
    }

    func testBilingualSurfacesAreTwoElementsNotOneString() {
        let hu = CopyDeck.resolve(.clearConfirmation, language: .hungarian)
        let de = CopyDeck.resolve(.clearConfirmation, language: .german)
        XCTAssertTrue(hu.text.hasPrefix("Minden beszélgetés törlődik"))
        XCTAssertTrue(de.text.hasPrefix("Alle Übersetzungen werden"))
        XCTAssertFalse(hu.text.contains(de.text), "the two halves must not be concatenated")
    }

    func testEndonymsNeverTranslate() {
        XCTAssertEqual(Language.hungarian.endonym, "Magyar")
        XCTAssertEqual(Language.german.endonym, "Deutsch")
        XCTAssertEqual(CopyDeck.resolve(.pairChip).text, "Magyar ⇄ Deutsch")
    }

    // MARK: forbidden strings (delta §10.7, scoped)

    func testNoStringMakesADetectionOrEstimateClaim() {
        let forbidden = [
            "detect", "Detect", "erkannt", "felismer", "auto-detect", "Auto-detect",
            "recognised", "recognized", "almost there", "about 3 seconds",
            "never leaves your device", "works everywhere",
        ]
        for (key, text) in CopyDeckTable.english {
            let lowered = text.lowercased()
            for needle in forbidden {
                XCTAssertFalse(lowered.contains(needle.lowercased()),
                               "\(key) contains a forbidden claim \"\(needle)\": \(text)")
            }
        }
    }

    /// §10.7 scopes the ban to configuration/connection claims and titles, and sanctions exactly
    /// four occurrences. A positive `Verified` outside them, or `Error` as a claim, is a defect.
    func testVerifiedAndErrorAppearOnlyWhereTheDeckSanctionsThem() {
        let sanctionedVerified: Set<String> = [
            "settings.service.broker.subline.verified",
            "settings.service.broker.subline.saved",
            "a11y.announce.brokerSaved",
            "a11y.announce.brokerRejected",
        ]
        for (key, text) in CopyDeckTable.english where text.contains("Verified") {
            XCTAssertTrue(sanctionedVerified.contains(key), "positive Verified outside the four: \(key)")
        }
        let errorTitles = CopyDeckTable.english.filter { $0.value == "Error" || $0.value == "Oops" }
        XCTAssertTrue(errorTitles.isEmpty, "Error/Oops may never be a title")
        let sanctionedError: Set<String> = ["settings.service.broker.detail.lastError"]
        for (key, text) in CopyDeckTable.english where text.contains("Error") {
            XCTAssertTrue(sanctionedError.contains(key), "Error as a claim outside the label: \(key)")
        }
    }

    func testNoConsentOrEngineVocabularyShips() {
        // `sheet.pair.onDevice` is a **retained but suppressed** base row (§10.1): it must never
        // render under `L01`, which the UI enforces by not building the typed sheet at all. The ban
        // applies to every other string.
        let banned: Set<String> = [
            "Disagree", "Review and agree", "Send speech to the service?",
            "Anonymous", "End-to-end encrypted", "Connected", "Token valid",
            "Works offline", "No connection needed", "HD voice", "Premium voice",
            "Access token", "Retrying…", "Resuming", "Reconnecting", "Continue where you left off",
        ]
        for (key, text) in CopyDeckTable.english where key != "sheet.pair.onDevice" {
            for needle in banned {
                XCTAssertFalse(text.contains(needle), "\(key) contains banned copy \"\(needle)\": \(text)")
            }
        }
        XCTAssertFalse(CopyDeckTable.english["dock.typeInstead", default: ""].isEmpty,
                       "the suppressed row is retained in the deck, not deleted")
    }

    /// `Translation failed` may not describe something the user caused (base §17.7, delta §6.4).
    /// The one other carrier is `B02`'s mid-turn announcement, which the deck issues on purpose.
    func testTranslationFailedIsOnlyAFailureTitle() {
        let carriers = CopyDeckTable.english.filter { $0.value.contains("Translation failed") }.keys
        XCTAssertEqual(Set(carriers), ["card.failed", "a11y.announce.b02.midTurn"])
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

    func testOnlyTheBackgroundRetentionGapIsStillOpen() {
        let open = SpecGapID.allCases.filter(\.isOpen)
        XCTAssertEqual(open, [.g2BackgroundRetention])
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
