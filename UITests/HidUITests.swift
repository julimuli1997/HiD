import XCTest

/// Two bugs the owner hit on the phone, reproduced on the real app in a simulator: a button that
/// did nothing and a switch that was forgotten.
///
/// These are deliberately *not* unit tests. `swift test` cannot reach `Sources/HidApp`, and the two
/// defects lived in the SwiftUI layer: a `switch` over `CopyKey` with a silent `default`, and a
/// preference that only ever existed in an `@Observable` object. A passing unit test proves the
/// mapping and the store; only a running app proves the button is wired and the file is read on the
/// next launch.
final class HidUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    // MARK: - Bug 2 — "front-page Open Settings does nothing"

    /// A fresh install shows `B01` (`Translation service not set up`). Its `Open Settings` must push
    /// `SET-1` **inside the app** — not jump to the iOS Settings app — and it must keep working on a
    /// second tap after coming back.
    func testTheFrontPageOpenSettingsButtonOpensTheAppSettingsScreen() {
        let app = XCUIApplication()
        app.launch()

        let openSettings = app.buttons["Open Settings"]
        XCTAssertTrue(openSettings.waitForExistence(timeout: 30),
                      "a fresh install shows the B01 banner with its one action")

        openSettings.tap()

        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10),
                      "tapping Open Settings must push the in-app Settings screen")
        XCTAssertEqual(app.state, .runningForeground,
                       "and it stays in the app: this is not the iOS Settings app")

        // Back out and tap again: the request must not be consumed once and lost.
        app.navigationBars["Settings"].buttons.firstMatch.tap()
        XCTAssertTrue(openSettings.waitForExistence(timeout: 10))
        openSettings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10),
                      "a second tap after a dismissal must work as well")
    }

    // MARK: - Bug 1 — "Settings disappear on close/reopen"

    /// The ordinary preference on `SET-1` survives a **cold relaunch**: `app.terminate()` then
    /// `app.launch()` is a new process, which is exactly what the owner does when they swipe the app
    /// away and open it again.
    func testTheAutoplaySwitchSurvivesAColdRelaunch() {
        let app = XCUIApplication()
        app.launch()
        openSettings(app)

        let toggle = app.switches["settings.autoplay"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "SET-1 shows the autoplay switch")

        // Normalise first, so the test does not depend on what an earlier run left on disk.
        if (toggle.value as? String) == "1" { toggle.tap() }
        XCTAssertEqual(toggle.value as? String, "0", "the switch starts off")

        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "1")

        app.terminate()
        app.launch()

        openSettings(app)
        let afterRelaunch = app.switches["settings.autoplay"]
        XCTAssertTrue(afterRelaunch.waitForExistence(timeout: 10))
        XCTAssertEqual(afterRelaunch.value as? String, "1",
                       "an ordinary setting must survive close/reopen")
    }

    // MARK: - helpers

    private func openSettings(_ app: XCUIApplication) {
        let gear = app.buttons["nav.settings.gear"]
        XCTAssertTrue(gear.waitForExistence(timeout: 30), "the toolbar gear is on the front page")
        gear.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10))
    }
}
