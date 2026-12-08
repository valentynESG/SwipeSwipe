import XCTest

/// UI scenarios for S01 r1. Run only in GitHub CI (./scripts/check ci).
/// They use the Debug-only `-UITestScenario` synthetic ports, so they never depend on the system
/// prompt or on personal media. Real permission transitions remain device evidence (TESTING.md).
final class GalleryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", scenario]
        app.launch()
        return app
    }

    // UI-S01-A01: explanation once, Continue, full gallery without Manage Selection.
    func testUIS01A01_continueToFullGallery() {
        let app = launch("grantFull")
        let proceed = app.buttons["access.continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 10))
        proceed.tap()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["gallery.manageSelection"].exists)
    }

    // UI-S01-A01: limited access opens the gallery with Manage Selection.
    func testUIS01A01_continueToLimitedGallery() {
        let app = launch("grantLimited")
        app.buttons["access.continue"].tap()
        XCTAssertTrue(app.buttons["gallery.manageSelection"].waitForExistence(timeout: 10))
    }

    // UI-S01-A02: denial offers Settings, restriction and unknown explain without a button.
    func testUIS01A02_deniedRestrictedUnknown() {
        var app = launch("grantDenied")
        app.buttons["access.continue"].tap()
        XCTAssertTrue(app.buttons["access.openSettings"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["access.continue"].exists, "never prompt again")
        app.terminate()

        app = launch("restricted")
        XCTAssertTrue(app.staticTexts["access.message"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.count, 0)
        app.terminate()

        app = launch("unknown")
        XCTAssertTrue(app.staticTexts["access.message"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.count, 0)
    }

    // UI-S01-A03: the grid scrolls lazily through synthetic images.
    func testUIS01A03_gridScrolls() {
        let app = launch("full")
        let grid = app.descendants(matching: .any)["gallery.grid"]
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["gallery.thumbnail"].firstMatch.waitForExistence(timeout: 10))
        grid.swipeUp()
        grid.swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.thumbnail"].firstMatch.exists)
    }

    // UI-S01-A04: unavailable items offer retry and a discovered-unavailable filter.
    func testUIS01A04_unavailableRetryAndFilter() {
        let app = launch("mixed")
        XCTAssertTrue(app.buttons["thumbnail.retry"].firstMatch.waitForExistence(timeout: 10))
        let filters = app.buttons["gallery.filters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        filters.tap()
        app.buttons["filters.availability.unavailable"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.unavailableGrid"].waitForExistence(timeout: 10))
        filters.tap()
        app.buttons["filters.availability.all"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].waitForExistence(timeout: 10))
    }

    // UI-S01-A05: empty and all-unavailable are distinct; limited shrink keeps Manage Selection.
    func testUIS01A05_emptyUnavailableAndShrink() {
        var app = launch("emptyLimited")
        XCTAssertTrue(app.staticTexts["gallery.empty"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["gallery.manageSelection"].exists)
        app.terminate()

        app = launch("allUnavailable")
        XCTAssertTrue(app.staticTexts["gallery.allUnavailable"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["gallery.empty"].exists)
        app.terminate()

        app = launch("limited")
        let manage = app.buttons["gallery.manageSelection"]
        XCTAssertTrue(manage.waitForExistence(timeout: 10))
        manage.tap()
        let thumbnails = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
        let shrunk = NSPredicate(format: "count == 3")
        expectation(for: shrunk, evaluatedWith: thumbnails)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(manage.exists)
    }
}
