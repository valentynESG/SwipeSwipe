import XCTest

/// UI scenarios for S03 r1. Run only in GitHub CI (./scripts/check ci).
/// They use the Debug-only `-UITestScenario` synthetic ports and a separate fixture store; each case
/// starts with `-UITestResetState`. Haptics cannot be observed here: Unit-S03-A04 counts them.
final class ActionUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", scenario, "-UITestResetState",
        ]
        app.launch()
        return app
    }

    private func openFirst(_ app: XCUIApplication) -> XCUIElement {
        let thumbnail = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 0)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        thumbnail.tap()
        let photo = app.descendants(matching: .any)["viewer.image"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        return photo
    }

    private func waitForValue(_ element: XCUIElement, prefix: String, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", prefix), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private func swipe(_ element: XCUIElement, dx: CGFloat, dy: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }

    // UI-S03-A01: Skip by button and by right swipe advances; the grid keeps every photo.
    func testUIS03A01_skipByButtonAndSwipe() {
        let app = launch("full")
        let photo = openFirst(app)
        waitForValue(photo, prefix: "1 of 240")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "2 of 240")
        swipe(photo, dx: 160, dy: 0)
        waitForValue(photo, prefix: "3 of 240")
        app.buttons["viewer.close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].waitForExistence(timeout: 10))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 0).exists)
    }

    // UI-S03-A02 and A03 with S07-A04 r3: favorite by up swipe, then Undo returns to the photo.
    func testUIS03A02_favoriteBySwipeThenUndo() {
        let app = launch("full")
        let photo = openFirst(app)
        swipe(photo, dx: 0, dy: -200)
        waitForValue(photo, prefix: "2 of 240")
        let undo = app.buttons["action.undo"]
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        waitForValue(photo, prefix: "1 of 240")
        XCTAssertFalse(app.buttons["action.undo"].isEnabled, "one level of Undo")
    }

    // UI-S03-A02: a rejected favorite stays on the photo with Try Again.
    func testUIS03A02_rejectedFavoriteOffersRetry() {
        let app = launch("rejectFavorite")
        let photo = openFirst(app)
        app.buttons["action.favorite"].tap()
        XCTAssertTrue(app.staticTexts["action.message"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["action.retry"].exists)
        waitForValue(photo, prefix: "1 of 240")
        XCTAssertFalse(app.buttons["action.undo"].isEnabled)
    }

    // UI-S03-A04: short and diagonal swipes do nothing; a zoomed photo takes no actions (up favorites
    // and down returns to the grid since S07 r3: see RefinementUITests).
    func testUIS03A04_ignoredSwipes() {
        let app = launch("full")
        let photo = openFirst(app)
        swipe(photo, dx: 0, dy: 40)
        swipe(photo, dx: 40, dy: 0)
        swipe(photo, dx: 150, dy: -150)
        waitForValue(photo, prefix: "1 of 240")
        photo.doubleTap()
        waitForValue(photo, prefix: "1 of 240, 200 percent")
        XCTAssertFalse(app.buttons["action.skip"].isEnabled)
        XCTAssertFalse(app.buttons["action.favorite"].isEnabled)
    }

    // UI-S03-A05: reviewing the last unreviewed photo returns to the grid with feedback.
    func testUIS03A05_allReviewedReturnsToGrid() {
        let app = launch("few")
        let photo = openFirst(app)
        waitForValue(photo, prefix: "1 of 3")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "2 of 3")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "3 of 3")
        app.buttons["action.skip"].tap()
        XCTAssertTrue(app.staticTexts["review.notice"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["review.notice"].label, "All photos reviewed.")
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].exists)
    }
}
