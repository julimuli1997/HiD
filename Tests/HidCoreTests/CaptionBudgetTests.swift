import XCTest
@testable import HidCore

/// `F-2` — the disabled-dock caption budget is a budget in **lines** (delta §1.6: 2/2/3/4), so these
/// tests assert the rendered line count, never the fragment count.
///
/// The expected line counts are CoreText measurements of the same strings at the same sizes and the
/// same usable width (`evidence/caption-metrics.txt`). The model in `CaptionMetrics` has to keep
/// agreeing with the renderer, not with itself.
final class CaptionBudgetTests: XCTestCase {

    /// The base spec's own example (`base §6.3.1`): three short blockers.
    private let threeShort: [DockFragment] = [.pair, .micOff, .offline]
    /// §10.5's four-fragment example.
    private let four: [DockFragment] = [.micOff, .notSetUp, .consentOff, .offline]
    /// The maximum the truth conditions allow — five (§1.6).
    private let five: [DockFragment] = [.pair, .micRestricted, .notSetUp, .consentOff, .offline]
    /// The longest list the closed vocabulary can produce (91 characters — §11.10's worst case).
    private let fiveLongest: [DockFragment] = [.pair, .micRestricted, .tokenRejected, .consentOff,
                                               .brokerUnreachable]

    private var state: AppState { Harness().state }

    // MARK: the defect

    /// Three short fragments fit two lines, so all three render. The shipped rule compared
    /// `texts.count` (3) with `lineBudget` (2) and produced `Pair unavailable + 2 more` — hiding two
    /// true blockers (§1.5 rule 2).
    func testThreeShortFragmentsAtBaseRenderAllThree() {
        let caption = state.dockCaption(fragments: threeShort, sizeClass: .base)

        XCTAssertEqual(caption.text, "Pair unavailable · Microphone off · Offline")
        XCTAssertEqual(caption.overflowCount, 0, "nothing is hidden")
        XCTAssertEqual(caption.lines, 1, "224 pt on a 288 pt line — one line against a two-line budget")
        XCTAssertEqual(caption.summary,
                       "Pair unavailable. Microphone off. Offline. Two talk buttons, disabled.")
        XCTAssertEqual(caption.buttonValue, "Unavailable, Pair unavailable, Microphone off, Offline")
    }

    /// §10.5's four-blocker example, at base, is one line. Nothing collapses.
    func testTheFourFragmentExampleFromTheDeltaRendersJoined() {
        let caption = state.dockCaption(fragments: four, sizeClass: .base)

        XCTAssertEqual(caption.text, "Microphone off · Not set up · Cloud off · Offline")
        XCTAssertEqual(caption.overflowCount, 0)
        XCTAssertEqual(caption.lines, 1)
    }

    /// Five fragments are the maximum, and at every size class the measured height is inside the
    /// budget — including AX5, which the shipped rule never measured at all.
    func testFiveFragmentsFitEverySizeClassBudget() {
        let expected: [(CaptionSizeClass, lines: Int)] = [(.base, 2), (.ax1Ax2, 2), (.ax3Ax4, 2), (.ax5, 3)]
        for (sizeClass, lines) in expected {
            let caption = state.dockCaption(fragments: five, sizeClass: sizeClass)
            XCTAssertEqual(caption.lines, lines, "\(sizeClass) measured height")
            XCTAssertLessThanOrEqual(caption.lines, sizeClass.lineBudget,
                                     "\(sizeClass): \(caption.lines) lines against a \(sizeClass.lineBudget)-line budget")
            XCTAssertEqual(caption.overflowCount, 0, "\(sizeClass): every fragment renders")
            XCTAssertEqual(caption.text,
                           "Pair unavailable · Microphone restricted · Not set up · Cloud off · Offline")
        }
    }

    /// The longest closed-vocabulary caption, at every size class, against §1.6's 2/2/3/4 table.
    func testTheLongestClosedVocabularyFitsEveryBudget() {
        let expected: [(CaptionSizeClass, lines: Int)] = [(.base, 2), (.ax1Ax2, 2), (.ax3Ax4, 3), (.ax5, 3)]
        for (sizeClass, lines) in expected {
            let caption = state.dockCaption(fragments: fiveLongest, sizeClass: sizeClass)
            XCTAssertEqual(caption.lines, lines)
            XCTAssertLessThanOrEqual(caption.lines, sizeClass.lineBudget)
            XCTAssertEqual(caption.overflowCount, 0)
            XCTAssertEqual(caption.text,
                           "Pair unavailable · Microphone restricted · Token rejected · Cloud off · Service unreachable")
        }
    }

    // MARK: the fallback, kept and counted

    /// The counted form is the fallback for a container narrower than the 320 pt floor. It must stay
    /// exactly as §1.6 defines it: the highest-ranked fragment as it renders alone, then the number
    /// of true blockers **not** shown.
    func testTheCountedFormAppearsWhenTheMeasuredTextExceedsTheBudget() {
        let caption = state.dockCaption(fragments: five, sizeClass: .base, availableWidth: 200)

        XCTAssertGreaterThan(caption.lines, CaptionSizeClass.base.lineBudget)
        XCTAssertEqual(caption.text, "Pair unavailable + 4 more")
        XCTAssertEqual(caption.overflowCount, 4, "never the total, never a count that includes the shown one")
        XCTAssertEqual(caption.summary,
                       "Pair unavailable. Microphone restricted. Not set up. Cloud off. Offline. Two talk buttons, disabled.",
                       "the accessibility summary names all five, uncollapsed")
        XCTAssertEqual(caption.buttonValue,
                       "Unavailable, Pair unavailable, Microphone restricted, Not set up, Cloud off, Offline")
        XCTAssertEqual(caption.fragments.count, 5, "the model keeps every fragment even when it counts")
    }

    // MARK: the geometry the decision is made against

    /// The table the budget comes from, unchanged and never smaller (§1.6: "never a smaller type
    /// size"; the dock grows, the type does not shrink).
    func testTheSizeClassTableNeverShrinksTheType() {
        XCTAssertEqual(CaptionSizeClass.allCases.map(\.lineBudget), [2, 2, 3, 4])
        XCTAssertEqual(CaptionSizeClass.allCases.map(\.captionPointSize), [11.5, 12.5, 14.5, 17])
        XCTAssertEqual(CaptionMetrics.narrowestDockWidth, 288, "320 pt device less the dock's 16 pt padding")
    }

    /// Guards the calibration: if the advance table or the deck strings drift, the model stops
    /// reproducing the measurements the budget was decided on, and this fails before the caption
    /// starts hiding a fragment.
    func testTheMetricModelReproducesTheCoreTextMeasurements() {
        // CoreText, 288 pt wide, from evidence/caption-metrics.txt.
        let measured: [(String, CaptionSizeClass, Double, Int)] = [
            ("Pair unavailable · Microphone off · Offline", .base, 224.40, 1),
            ("Microphone off · Not set up · Cloud off · Offline", .base, 256.60, 1),
            ("Pair unavailable · Microphone restricted · Not set up · Cloud off · Offline", .base, 389.07, 2),
            ("Pair unavailable · Microphone restricted · Token rejected · Cloud off · Service unreachable", .ax5, 676.25, 3),
        ]
        for (text, sizeClass, measuredWidth, measuredLines) in measured {
            let width = CaptionMetrics.width(of: text, sizeClass: sizeClass)
            XCTAssertEqual(width, measuredWidth, accuracy: measuredWidth * 0.02,
                           "\(sizeClass) width of \"\(text)\"")
            XCTAssertEqual(CaptionMetrics.lineCount(of: text, sizeClass: sizeClass), measuredLines,
                           "\(sizeClass) line count of \"\(text)\"")
        }
    }
}
