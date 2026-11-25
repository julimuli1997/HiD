import XCTest
@testable import HidCore

/// Spec §2.1 D2 / ADR §4: A = Magyar (HU→DE), B = Deutsch (DE→HU). The pair is fixed.
final class DirectionTests: XCTestCase {

    func testSpeakerAHoldsHungarianToGerman() {
        let direction = Direction(speaker: .a)
        XCTAssertEqual(direction.source, .hungarian)
        XCTAssertEqual(direction.target, .german)
        XCTAssertEqual(direction.wireCode, "hu-de")
    }

    func testSpeakerBHoldsGermanToHungarian() {
        let direction = Direction(speaker: .b)
        XCTAssertEqual(direction.source, .german)
        XCTAssertEqual(direction.target, .hungarian)
        XCTAssertEqual(direction.wireCode, "de-hu")
    }

    /// The spoken language is a property of the speaker, never of the text or of a
    /// detector (D2: no automatic language detection).
    func testDirectionIsDerivedFromSpeakerOnly() {
        XCTAssertEqual(Direction(speaker: .a).sourceLocale, "hu-HU")
        XCTAssertEqual(Direction(speaker: .a).targetLocale, "de-DE")
        XCTAssertEqual(Direction(speaker: .b).sourceLocale, "de-DE")
        XCTAssertEqual(Direction(speaker: .b).targetLocale, "hu-HU")
    }

    /// §6.1 / §12.1: the direction line and the VoiceOver sentence are generated from the
    /// locked direction so a card can never show a pair it did not translate.
    func testDirectionLineAndAccessibilitySentence() {
        XCTAssertEqual(Direction(speaker: .a).headerLine, "MAGYAR → DEUTSCH")
        XCTAssertEqual(Direction(speaker: .b).headerLine, "DEUTSCH → MAGYAR")
        XCTAssertEqual(
            Direction(speaker: .a).accessibilitySentence,
            "Speaker A, Hungarian, translated to German"
        )
        XCTAssertEqual(
            Direction(speaker: .b).accessibilitySentence,
            "Speaker B, German, translated to Hungarian"
        )
    }

    /// §17.1 `card.playTarget` and the panel's language tag are per-target-language.
    func testTargetLanguageStringsFollowTheTargetNotTheUI() {
        let huToDe = Direction(speaker: .a)
        XCTAssertEqual(huToDe.targetLanguageTag, "DEUTSCH")
        XCTAssertEqual(huToDe.playAccessibilityLabel, "Play German translation")
        XCTAssertEqual(huToDe.targetLocaleShort, "de")

        let deToHu = Direction(speaker: .b)
        XCTAssertEqual(deToHu.targetLanguageTag, "MAGYAR")
        XCTAssertEqual(deToHu.playAccessibilityLabel, "Play Hungarian translation")
        XCTAssertEqual(deToHu.targetLocaleShort, "hu")
    }

    /// Round-trips through the wire enum used by `start`/`ready`/`mt.final`.
    func testWireCodeRoundTrip() {
        for speaker in Speaker.allCases {
            let direction = Direction(speaker: speaker)
            XCTAssertEqual(Direction(wireCode: direction.wireCode), direction)
        }
        XCTAssertNil(Direction(wireCode: "de-fr"))
    }
}
