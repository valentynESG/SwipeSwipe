import XCTest

/// UI scenarios for S05, with the scope in Settings › Photos Shown and the totals in Analytics since the
/// Progress screen and review progress were removed (S07-A62, S07-A63). Run only in GitHub CI (./scripts/check ci), on the Debug-only synthetic
/// scenarios: `full` (240 photos, every sixth without a size estimate), `mixed` (every fifth photo
/// cloud-only) and `limited` (12 photos; Manage Selection keeps 3).
final class ProgressUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ scenario: String = "full") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", scenario, "-UITestResetState",
        ]
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// Settings › Photos Shown (S07-A62), from the gallery.
    private func openSettings(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10))
        app.openMenu()
        XCTAssertTrue(app.buttons["menu.settings"].waitForExistence(timeout: 5))
        app.buttons["menu.settings"].tap()
        XCTAssertTrue(element(app, "progress.scope.showing").waitForExistence(timeout: 10))
    }

    /// Profile › Analytics with the deletion totals (S07-A51), from the gallery.
    private func openAnalytics(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10))
        app.openMenu()
        XCTAssertTrue(app.buttons["menu.profile"].waitForExistence(timeout: 5))
        app.buttons["menu.profile"].tap()
        XCTAssertTrue(app.buttons["profile.analytics"].waitForExistence(timeout: 5))
        app.buttons["profile.analytics"].tap()
        XCTAssertTrue(element(app, "analytics.deleted").waitForExistence(timeout: 10))
    }

    /// Back to the gallery from a pushed page, closing the drawer Back reopens (S07-A65).
    private func backToGallery(_ app: XCUIApplication) {
        app.backToGallery()
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 5))
    }

    private func open(_ app: XCUIApplication, index: Int) -> XCUIElement {
        let thumbnail = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
            .element(boundBy: index)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        thumbnail.tap()
        let photo = element(app, "viewer.image")
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        return photo
    }

    private func waitForValue(_ element: XCUIElement, prefix: String, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", prefix), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private func applyLatest(_ app: XCUIApplication, _ text: String) {
        let input = app.textFields["progress.scope.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        let current = (input.value as? String) ?? ""
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
        app.buttons["progress.scope.apply"].tap()
    }

    // UI-S05-A01: invalid N is rejected and the prior scope stays; a valid N scopes; All Photos restores.
    func testUIS05A01_latestNRejectsInvalidInputAndRestoresAll() {
        let app = launch()
        openSettings(app)
        XCTAssertEqual(element(app, "progress.scope.showing").label, "Photos shown: 240 of 240")
        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "0")
        XCTAssertTrue(element(app, "progress.scope.invalid").waitForExistence(timeout: 5))
        XCTAssertEqual(element(app, "progress.scope.showing").label, "Photos shown: 240 of 240")
        applyLatest(app, "12")
        let showing = element(app, "progress.scope.showing")
        expectation(for: NSPredicate(format: "label == %@", "Photos shown: 12 of 240"), evaluatedWith: showing)
        waitForExpectations(timeout: 10)
        applyLatest(app, "500")
        XCTAssertTrue(element(app, "progress.scope.clamped").waitForExistence(timeout: 10))
        app.segmentedControls.buttons["All Photos"].tap()
        expectation(for: NSPredicate(format: "label == %@", "Photos shown: 240 of 240"), evaluatedWith: showing)
        waitForExpectations(timeout: 10)
    }

    // UI-S05-A02: largest first shows each size, with unknown sizes labelled and last.
    func testUIS05A02_largestFirstLabelsKnownAndUnknownSizes() {
        let app = launch()
        openSettings(app)
        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "12")
        backToGallery(app)
        app.buttons["gallery.sort"].tap()
        app.buttons["sort.largest"].tap()
        let captions = app.descendants(matching: .any).matching(identifier: "thumbnail.size")
        XCTAssertTrue(captions.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(captions.count, 12)
        // Photos 5 and 11 have no estimate: the last two cells.
        XCTAssertEqual(captions.element(boundBy: 10).label, "Size unknown")
        XCTAssertEqual(captions.element(boundBy: 11).label, "Size unknown")
        XCTAssertTrue(captions.element(boundBy: 0).label.hasSuffix("MB"))
    }

    // UI-S07-A63: no review progress. Skip moves in the displayed order and stays on the last photo; nothing
    // shows a reviewed mark or notice; the header count is the photos in the view and opens nothing; a saved
    // "Previous Photo" is still honored after queueing (S07-A62).
    func testUIS07A63_noReviewProgressAndAStaticPhotoCount() {
        let app = launch("mixed")
        let count = element(app, "progress.button")
        XCTAssertTrue(count.waitForExistence(timeout: 10))
        XCTAssertEqual(count.label, "240 photos in this view")
        XCTAssertFalse(app.buttons["progress.button"].exists, "the count is not a button")
        count.tap()
        XCTAssertFalse(element(app, "progress.screen").waitForExistence(timeout: 2), "no Progress screen")

        app.openMenu()
        XCTAssertTrue(app.buttons["menu.settings"].waitForExistence(timeout: 5))
        app.buttons["menu.settings"].tap()
        XCTAssertTrue(app.buttons["afterQueue.previous"].waitForExistence(timeout: 5))
        app.buttons["afterQueue.previous"].tap()
        XCTAssertTrue(app.buttons["afterQueue.previous"].isSelected, "a checkmark beside the current choice")
        backToGallery(app)

        let photo = open(app, index: 0)
        waitForValue(photo, prefix: "1 of 240")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "2 of 240")
        XCTAssertFalse(element(app, "viewer.reviewed").exists, "no reviewed mark")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "1 of 240")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "2 of 240")
        app.buttons["viewer.close"].tap()
        XCTAssertFalse(element(app, "review.notice").exists, "no review notice")

        openSettings(app)
        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "3")
        waitForLabel(element(app, "progress.scope.showing"), "Photos shown: 3 of 240")
        backToGallery(app)
        waitForLabel(element(app, "progress.button"), "3 photos in this view")

        let last = open(app, index: 2)
        waitForValue(last, prefix: "3 of 3")
        app.buttons["action.skip"].tap()
        XCTAssertTrue(last.exists, "the last photo stays open")
        waitForValue(last, prefix: "3 of 3")
    }

    // UI-S05-A05: a grant change removes a queued photo; the queue keeps it without showing its media,
    // it cannot be deleted, and nothing is counted as deleted.
    func testUIS05A05_grantChangeKeepsQueuedPhotoWithoutMediaOrCount() {
        let app = launch("limited")
        let photo = open(app, index: 4)
        waitForValue(photo, prefix: "5 of 12")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "6 of 12")
        app.buttons["viewer.close"].tap()

        let manage = app.buttons["gallery.manageSelection"]
        XCTAssertTrue(manage.waitForExistence(timeout: 10))
        manage.tap()
        let thumbnails = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
        expectation(for: NSPredicate(format: "count == 3"), evaluatedWith: thumbnails)
        waitForExpectations(timeout: 10)

        let badge = app.buttons["queue.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        XCTAssertEqual(badge.label, "Queued for deletion: 1", "the removed photo stays queued")
        badge.tap()
        let row = element(app, "queue.row")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let reason = app.staticTexts["queue.reason"]
        XCTAssertTrue(reason.waitForExistence(timeout: 10))
        XCTAssertEqual(reason.label, "No longer in your library.")
        XCTAssertEqual(
            row.descendants(matching: .any).matching(identifier: "gallery.thumbnail").count, 0,
            "no media for a photo the app can no longer access")
        XCTAssertFalse(app.buttons["queue.deleteSelected"].isEnabled)
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals are in Analytics (S07-A51)")
        app.buttons["queue.close"].tap()

        openSettings(app)
        XCTAssertEqual(element(app, "progress.scope.showing").label, "Photos shown: 3 of 3")
        backToGallery(app)
        openAnalytics(app)
        XCTAssertEqual(element(app, "analytics.deleted").label, "0", "external removal is never counted")
    }

    // UI-S05-A06: a confirmed batch with one unknown size shows an estimate of the known size, the
    // unknown count, and totals that do not change with the scope.
    func testUIS05A06_deletedEstimateCountsKnownSizesAndUnknownSeparately() {
        let app = launch("full")
        // Photo 11 has no size estimate; photo 12 has one. Queueing goes to the next photo (S07-A02).
        let photo = open(app, index: 11)
        waitForValue(photo, prefix: "12 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "13 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "14 of 240")
        app.buttons["queue.badge"].tap()
        let delete = app.buttons["queue.deleteSelected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        waitForLabel(delete, "Delete Selected (2)")
        delete.tap()
        XCTAssertTrue(app.staticTexts["queue.deletedMessage"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals are in Analytics (S07-A51)")
        app.buttons["queue.close"].tap()
        app.buttons["viewer.close"].tap()

        openAnalytics(app)
        XCTAssertEqual(element(app, "analytics.deleted").label, "2")
        let estimate = element(app, "analytics.estimate").label
        XCTAssertTrue(estimate.hasPrefix("About "), estimate)
        XCTAssertTrue(estimate.hasSuffix("MB"), estimate)
        XCTAssertEqual(element(app, "analytics.unknownSizes").label, "Size unknown for 1 photo.")
        backToGallery(app)

        openSettings(app)
        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "3")
        waitForLabel(element(app, "progress.scope.showing"), "Photos shown: 3 of 238")
        backToGallery(app)
        openAnalytics(app)
        XCTAssertEqual(element(app, "analytics.deleted").label, "2", "totals are independent of the scope")
        XCTAssertEqual(element(app, "analytics.estimate").label, estimate)
        XCTAssertEqual(element(app, "analytics.unknownSizes").label, "Size unknown for 1 photo.")
    }
}
