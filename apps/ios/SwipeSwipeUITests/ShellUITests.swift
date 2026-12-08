import XCTest

/// UI smoke for S00 r1, updated for the S01 first surface. Runs only in GitHub CI (./scripts/check ci).
final class ShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // UI-S00-A02 / UI-S00-A03: the shell shows the localized title, no prompt and no controls.
    func testUIS00A02_launchShowsLocalizedShellWithoutPromptOrControls() {
        let app = XCUIApplication()
        // Undetermined access, deterministic regardless of the simulator's Photos grant.
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", "grantFull"]
        app.launch()

        let title = app.staticTexts["shell.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "localized shell title not shown")
        XCTAssertEqual(title.label, "Swipe Swipe")
        // Since S01 the first surface explains Photos access; its only control is the active Continue.
        XCTAssertTrue(app.staticTexts["access.message"].exists)
        XCTAssertEqual(app.buttons.count, 1, "no inactive feature controls")
        XCTAssertTrue(app.buttons["access.continue"].isEnabled)

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertEqual(springboard.alerts.count, 0, "no permission prompt")
        XCTAssertEqual(app.alerts.count, 0)
    }
}
