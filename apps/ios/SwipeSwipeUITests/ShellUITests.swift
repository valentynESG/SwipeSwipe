import XCTest

/// UI smoke for S00 r1. Runs only in GitHub CI (./scripts/check ci).
final class ShellUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    // UI-S00-A02 / UI-S00-A03: the shell shows the localized title, no prompt and no controls.
    func testUIS00A02_launchShowsLocalizedShellWithoutPromptOrControls() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let title = app.staticTexts["shell.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "localized shell title not shown")
        XCTAssertEqual(title.label, "Swipe Swipe")
        XCTAssertTrue(app.staticTexts["shell.subtitle"].exists)
        XCTAssertEqual(app.buttons.count, 0, "no inactive feature controls")

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertEqual(springboard.alerts.count, 0, "no permission prompt")
        XCTAssertEqual(app.alerts.count, 0)
    }
}
