import XCTest

/// UI scenarios for S05 r1. Run only in GitHub CI (./scripts/check ci), on the Debug-only synthetic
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

    private func openProgress(_ app: XCUIApplication) {
        let button = app.buttons["progress.button"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        XCTAssertTrue(element(app, "progress.scope.showing").waitForExistence(timeout: 10))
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
        openProgress(app)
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
        openProgress(app)
        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "12")
        app.buttons["progress.done"].tap()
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

    // UI-S05-A04: Review Again revisits a skipped photo once, then returns to the grid.
    func testUIS05A04_reviewAgainRevisitsASkippedPhoto() {
        let app = launch()
        let thumbnail = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 0)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        thumbnail.tap()
        XCTAssertTrue(app.buttons["action.skip"].waitForExistence(timeout: 10))
        app.buttons["action.skip"].tap()
        app.buttons["viewer.close"].tap()
        openProgress(app)
        XCTAssertEqual(element(app, "progress.reviewed").label, "1")
        app.buttons["progress.reviewAgain"].tap()
        let photo = element(app, "viewer.image")
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "viewer.reviewAgain").exists)
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "1 of 240"), evaluatedWith: photo)
        waitForExpectations(timeout: 10)
        app.buttons["action.skip"].tap()
        XCTAssertTrue(element(app, "review.notice").waitForExistence(timeout: 10), "the pass ends on the grid")
    }

    // UI-S05-A03: each photo counts once as reviewed, queued, not on this iPhone or left to review;
    // never-opened photos are reported as not verified, and the counts follow the scope.
    func testUIS05A03_statsSeparateReviewedQueuedUnavailableAndUnverified() {
        let app = launch("mixed")
        // A saved "Go to Previous Photo" is honored (S07-A02), so queueing photo 1 returns to photo 0.
        app.buttons["gallery.sort"].tap()
        app.buttons["afterQueue.previous"].tap()
        // Photo 0: Skip (reviewed). Photo 1: opened (local), then queued; the viewer goes back to photo 0.
        let photo = open(app, index: 0)
        waitForValue(photo, prefix: "1 of 240")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "2 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "1 of 240")
        app.buttons["viewer.close"].tap()
        // Photo 4 is cloud-only: the viewer learns it is not on this iPhone.
        _ = open(app, index: 4)
        XCTAssertTrue(element(app, "viewer.status").waitForExistence(timeout: 10))
        app.buttons["viewer.close"].tap()

        openProgress(app)
        XCTAssertEqual(element(app, "progress.reviewed").label, "1")
        XCTAssertEqual(element(app, "progress.queued").label, "1")
        XCTAssertEqual(element(app, "progress.unavailable").label, "1")
        XCTAssertEqual(element(app, "progress.remaining").label, "237")
        XCTAssertEqual(
            element(app, "progress.unverified").label,
            "237 of them haven't been opened yet, so it isn't known whether they're on this iPhone.")

        // Latest 3 (photos 0 to 2): reviewed, queued and one never-opened photo.
        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "3")
        waitForLabel(element(app, "progress.scope.showing"), "Photos shown: 3 of 240")
        XCTAssertEqual(element(app, "progress.reviewed").label, "1")
        XCTAssertEqual(element(app, "progress.queued").label, "1")
        XCTAssertEqual(element(app, "progress.unavailable").label, "0")
        XCTAssertEqual(element(app, "progress.remaining").label, "1")
        XCTAssertEqual(
            element(app, "progress.unverified").label,
            "1 of them hasn't been opened yet, so it isn't known whether it's on this iPhone.")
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
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals moved to Settings and Progress (S07-A08)")
        app.buttons["queue.done"].tap()

        openProgress(app)
        XCTAssertEqual(element(app, "progress.scope.showing").label, "Photos shown: 3 of 3")
        XCTAssertEqual(element(app, "progress.queued").label, "0")
        XCTAssertEqual(element(app, "progress.deleted").label, "0", "external removal is never counted")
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
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals moved to Settings and Progress (S07-A08)")
        app.buttons["queue.done"].tap()
        app.buttons["viewer.close"].tap()

        openProgress(app)
        XCTAssertEqual(element(app, "progress.deleted").label, "2")
        let estimate = element(app, "progress.estimate").label
        XCTAssertTrue(estimate.hasPrefix("About "), estimate)
        XCTAssertTrue(estimate.hasSuffix("MB"), estimate)
        XCTAssertEqual(element(app, "progress.unknownSizes").label, "Size unknown for 1 photo.")

        app.segmentedControls.buttons["Latest"].tap()
        applyLatest(app, "3")
        waitForLabel(element(app, "progress.scope.showing"), "Photos shown: 3 of 238")
        XCTAssertEqual(element(app, "progress.deleted").label, "2", "totals are independent of the scope")
        XCTAssertEqual(element(app, "progress.estimate").label, estimate)
        XCTAssertEqual(element(app, "progress.unknownSizes").label, "Size unknown for 1 photo.")
    }
}
