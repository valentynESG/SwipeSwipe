import XCTest

/// UI scenarios for S02 r1. Run only in GitHub CI (./scripts/check ci).
/// They use the Debug-only `-UITestScenario` synthetic ports and a separate fixture store; the first
/// launch of each case passes `-UITestResetState`. Filmstrip cancellation by the system cannot be
/// automated reliably: Unit-S02-A02 covers it with injected cancellation.
final class ViewerUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ scenario: String, reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", scenario]
        if reset { app.launchArguments.append("-UITestResetState") }
        app.launch()
        return app
    }

    private func thumbnail(_ app: XCUIApplication, _ index: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: index)
    }

    private func image(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["viewer.image"]
    }

    private func waitForValue(_ element: XCUIElement, prefix: String, timeout: TimeInterval = 10) {
        let predicate = NSPredicate(format: "value BEGINSWITH %@", prefix)
        expectation(for: predicate, evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    // UI-S02-A01: open from the grid, double tap toggles fit and 2x, pinch is clamped, date only.
    func testUIS02A01_openZoomAndDate() {
        let app = launch("full", reset: true)
        XCTAssertTrue(thumbnail(app, 0).waitForExistence(timeout: 10))
        thumbnail(app, 0).tap()
        let photo = image(app)
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        waitForValue(photo, prefix: "1 of 240, 100 percent")
        XCTAssertEqual(app.staticTexts["viewer.date"].label, "November 30, 2026")

        photo.doubleTap()
        waitForValue(photo, prefix: "1 of 240, 200 percent")
        photo.doubleTap()
        waitForValue(photo, prefix: "1 of 240, 100 percent")
        photo.pinch(withScale: 8, velocity: 4)
        let value = photo.value as? String ?? ""
        let percent = Int(value.components(separatedBy: ", ").last?.components(separatedBy: " ").first ?? "") ?? 0
        XCTAssertGreaterThan(percent, 100)
        XCTAssertLessThanOrEqual(percent, 400, "pinch is clamped to 4x")

        app.buttons["viewer.close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].waitForExistence(timeout: 10))
    }

    // UI-S02-A02: press and drag the filmstrip, release selects; a tap selects the tapped item.
    func testUIS02A02_scrubFilmstripAndRelease() {
        let app = launch("full", reset: true)
        XCTAssertTrue(thumbnail(app, 0).waitForExistence(timeout: 10))
        thumbnail(app, 0).tap()
        let strip = app.descendants(matching: .any)["viewer.filmstrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        let center = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Three items of 46 points: the strip follows the finger, so dragging left moves forward.
        center.press(forDuration: 0.2, thenDragTo: center.withOffset(CGVector(dx: -138, dy: 0)))
        waitForValue(image(app), prefix: "4 of 240")
        XCTAssertEqual(strip.value as? String, "4 of 240")

        center.withOffset(CGVector(dx: 46, dy: 0)).tap()
        waitForValue(image(app), prefix: "5 of 240")
    }

    // UI-S02-A03: switching to oldest first keeps unknown dates last and reopens in the new order.
    func testUIS02A03_switchSortOrder() {
        let app = launch("full", reset: true)
        let sort = app.buttons["gallery.sort"]
        XCTAssertTrue(sort.waitForExistence(timeout: 10))
        XCTAssertEqual(sort.value as? String, "Newest First")
        sort.tap()
        app.buttons["sort.oldest"].tap()
        let oldest = NSPredicate(format: "value == %@", "Oldest First")
        expectation(for: oldest, evaluatedWith: sort)
        waitForExpectations(timeout: 10)

        thumbnail(app, 0).tap()
        waitForValue(image(app), prefix: "1 of 240")
        XCTAssertEqual(app.staticTexts["viewer.date"].label, "April 5, 2026")
        app.buttons["viewer.close"].tap()

        app.terminate()
        let relaunched = launch("full", reset: false)
        XCTAssertTrue(relaunched.buttons["gallery.sort"].waitForExistence(timeout: 10), "opens the grid (S07-A12)")
        XCTAssertEqual(relaunched.buttons["gallery.sort"].value as? String, "Oldest First", "sort is persisted")
    }

    // UI-S07-A12 (supersedes UI-S02-A04): a fresh launch opens the grid with no photo selected, whatever
    // photo was open when the process ended; sending the app to the background keeps the viewer.
    func testUIS07A12_freshLaunchOpensGridAndBackgroundKeepsTheSession() {
        var app = launch("full", reset: true)
        XCTAssertTrue(thumbnail(app, 5).waitForExistence(timeout: 10))
        thumbnail(app, 5).tap()
        waitForValue(image(app), prefix: "6 of 240")

        // Same process: Home, then back.
        XCUIDevice.shared.press(.home)
        app.activate()
        waitForValue(image(app), prefix: "6 of 240")
        sleep(1)
        app.terminate()

        app = launch("full", reset: false)
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].waitForExistence(timeout: 10))
        XCTAssertFalse(image(app).exists, "the last photo is not reopened")
    }
}
