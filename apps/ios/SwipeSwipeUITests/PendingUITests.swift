import XCTest

/// UI scenarios for S04 r1 and the S03 storage decision. Run only in GitHub CI (./scripts/check ci).
/// They use the Debug-only `-UITestScenario` synthetic ports, whose deletion stands in for the system
/// confirmation; the real Photos confirmation is covered by the owner demo on the seeded synthetic library.
final class PendingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ scenario: String, reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", scenario]
        if reset { app.launchArguments.append("-UITestResetState") }
        app.launch()
        return app
    }

    private func open(_ app: XCUIApplication, index: Int) -> XCUIElement {
        let thumbnail = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: index)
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

    private func swipeLeft(_ element: XCUIElement) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -180, dy: 0)))
    }

    // UI-S04-A01 / A02 with S07-A12: left swipe and Queue queue photos and go to the next photo
    // (S07-A02); a fresh launch starts with an empty queue, no open photo and no Undo.
    func testUIS04A01_queueBySwipeAndButtonThenFreshLaunchIsEmpty() {
        var app = launch("full")
        let photo = open(app, index: 3)
        waitForValue(photo, prefix: "4 of 240")
        swipeLeft(photo)
        waitForValue(photo, prefix: "5 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "6 of 240")
        XCTAssertTrue(app.buttons["queue.badge"].exists)
        XCTAssertTrue(app.buttons["action.undo"].isEnabled)

        app.terminate()
        app = launch("full", reset: false)
        XCTAssertTrue(app.descendants(matching: .any)["gallery.grid"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["queue.badge"].exists, "the abandoned queue is cleared")
        XCTAssertFalse(app.descendants(matching: .any)["viewer.image"].exists, "no photo is reopened")
        // The cleared photos are not left reviewed: their thumbnails carry no reviewed mark.
        app.buttons["progress.button"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["progress.screen"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any)["progress.reviewed"].label, "0")
        XCTAssertEqual(app.descendants(matching: .any)["progress.queued"].label, "0")
    }

    // UI-S04-A03 / A05: review the queue, remove one row, delete the rest, and see the count.
    func testUIS04A03_removeOneThenDeleteSelected() {
        let app = launch("full")
        let photo = open(app, index: 3)
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "5 of 240")
        app.buttons["action.queue"].tap()
        app.buttons["queue.badge"].tap()
        let rows = app.descendants(matching: .any).matching(identifier: "queue.row")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10))
        app.buttons.matching(identifier: "queue.remove").element(boundBy: 0).tap()
        XCTAssertEqual(rows.count, 1)
        let delete = app.buttons["queue.deleteSelected"]
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        XCTAssertTrue(app.staticTexts["queue.deletedMessage"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals moved to Settings and Progress (S07-A08)")
        XCTAssertTrue(app.staticTexts["queue.empty"].exists)
    }

    // UI-S04-A04: cancelling the confirmation keeps the queue and counts nothing.
    func testUIS04A04_cancelKeepsQueueAndCount() {
        let app = launch("cancelDeletion")
        let photo = open(app, index: 3)
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "5 of 240")
        app.buttons["queue.badge"].tap()
        let delete = app.buttons["queue.deleteSelected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(app.staticTexts["queue.message"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["queue.retry"].exists)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "queue.row").count, 1)
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals moved to Settings and Progress (S07-A08)")
    }

    // UI-S03 storage: a failed migration explains itself and Try Again opens the kept store.
    // UI-S07-A28/A29: a queue thumbnail opens that photo; a swipe or side tap changes nothing; the trash
    // toggles the row's checkbox in either direction and closes the preview to the same queue, with the count
    // already updated; the photo stays queued.
    func testUIS07A29_previewTrashTogglesSelectionAndReturnsToTheQueue() {
        let app = launch("full")
        let photo = open(app, index: 3)
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "5 of 240")
        app.buttons["action.queue"].tap()
        app.buttons["queue.badge"].tap()
        let rows = app.descendants(matching: .any).matching(identifier: "queue.row")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10))
        let delete = app.buttons["queue.deleteSelected"]
        let checkbox = app.buttons.matching(identifier: "queue.select").element(boundBy: 0)
        XCTAssertEqual(delete.label, "Delete Selected (2)")
        XCTAssertEqual(checkbox.value as? String, "Selected")

        func openFirst() -> XCUIElement {
            rows.element(boundBy: 0).descendants(matching: .any)
                .matching(identifier: "gallery.thumbnail").firstMatch.tap()
            let trash = app.buttons["queue.preview.trash"]
            XCTAssertTrue(trash.waitForExistence(timeout: 10))
            return trash
        }

        // Swipes and side taps do nothing: the same photo, the same selection.
        var trash = openFirst()
        XCTAssertEqual(trash.label, "Deselect for deletion")
        let image = app.descendants(matching: .any)["viewer.image"]
        XCTAssertTrue(image.exists)
        XCTAssertFalse(app.buttons["action.queue"].exists, "no viewer actions in the preview")
        swipeLeft(image)
        image.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(trash.exists, "still the preview")
        XCTAssertEqual(trash.label, "Deselect for deletion", "the selection is unchanged")

        // Checked → unchecked: the preview closes, the queue shows the change at once.
        trash.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["queue.preview.trash"].exists, "the preview closed")
        XCTAssertEqual(rows.count, 2, "both photos stay queued")
        XCTAssertEqual(checkbox.value as? String, "Not selected")
        XCTAssertEqual(delete.label, "Delete Selected (1)")

        // Unchecked → checked: the same.
        trash = openFirst()
        XCTAssertEqual(trash.label, "Select for deletion")
        trash.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["queue.preview.trash"].exists, "the preview closed")
        XCTAssertEqual(rows.count, 2, "both photos stay queued")
        XCTAssertEqual(checkbox.value as? String, "Selected")
        XCTAssertEqual(delete.label, "Delete Selected (2)")

        // Back without the button changes nothing.
        _ = openFirst()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        XCTAssertEqual(delete.label, "Delete Selected (2)")
    }

    func testUIS03_failedMigrationTryAgain() {
        let app = launch("migrationFailed")
        let message = app.staticTexts["storage.message"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        app.buttons["storage.retry"].tap()
        XCTAssertFalse(message.waitForExistence(timeout: 2))
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Oldest First", "the kept sort is back")
    }
}
