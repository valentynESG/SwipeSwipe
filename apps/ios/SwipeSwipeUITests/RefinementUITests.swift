import XCTest

/// UI scenarios for S07 r1. Run only in GitHub CI (./scripts/check ci), on the Debug-only synthetic
/// `full` scenario with a separate fixture store. Animation feel, readability and the filmstrip on a
/// real library stay owner checks on iPhone 13.
final class RefinementUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", "full"]
        if reset { app.launchArguments.append("-UITestResetState") }
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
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

    private func swipe(_ element: XCUIElement, dx: CGFloat, dy: CGFloat) {
        let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }

    // UI-S07-A01 / A10: the menu icon sits right of sort and filter; the drawer has exactly Settings and
    // Analytics; Settings holds appearance (and Show gesture guide, S07 r5); a swatch applies with a checkmark and survives a relaunch;
    // Back returns to the grid at the same scroll position.
    func testUIS07A10_sideMenuSettingsAndBackKeepScroll() {
        var app = launch()
        let menu = app.buttons["gallery.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCTAssertLessThan(menu.frame.maxX, app.buttons["gallery.sort"].frame.minX, "at the left, before the controls")
        XCTAssertGreaterThanOrEqual(menu.frame.width, 44)
        let thumbnails = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
        XCTAssertEqual(
            thumbnails.element(boundBy: 3).frame.minY, thumbnails.element(boundBy: 0).frame.minY, "four columns")

        // Scroll, remember a visible photo's position, then visit Settings.
        element(app, "gallery.grid").swipeUp()
        let marker = thumbnails.element(boundBy: 40)
        let markerY = marker.exists ? marker.frame.minY : nil
        menu.tap()
        XCTAssertTrue(element(app, "menu.drawer").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["menu.settings"].exists)
        XCTAssertFalse(app.buttons["menu.analytics"].exists, "Analytics moved into Profile (S07-A37)")
        app.buttons["menu.settings"].tap()
        // Colors are on Settings › Appearance (S07-A49).
        XCTAssertTrue(app.buttons["settings.appearance"].waitForExistence(timeout: 5))
        app.buttons["settings.appearance"].tap()
        let nearBlack = app.buttons["settings.swatch.nearBlack"]
        XCTAssertTrue(nearBlack.waitForExistence(timeout: 10))
        XCTAssertFalse(element(app, "menu.drawer").exists, "the drawer closed")
        XCTAssertFalse(element(app, "analytics.deleted").exists, "Settings has no statistics")
        XCTAssertTrue(nearBlack.isSelected, "Near Black by default")
        for preset in ["black", "graphite", "deepPurple", "midnightBlue", "forest"] {
            XCTAssertTrue(app.buttons["settings.swatch.\(preset)"].exists, preset)
        }
        XCTAssertTrue(element(app, "settings.background.custom").exists, "custom color picker")
        app.buttons["settings.swatch.forest"].tap()
        XCTAssertTrue(app.buttons["settings.swatch.forest"].isSelected)
        app.backToGallery()
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "back on the grid")
        if let markerY {
            XCTAssertEqual(marker.frame.minY, markerY, accuracy: 1, "same scroll position")
        }

        menu.tap()
        XCTAssertTrue(element(app, "menu.drawer").waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        sleep(1)
        XCTAssertFalse(element(app, "menu.drawer").exists, "tapping outside closes it")

        app.terminate()
        app = launch(reset: false)
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10))
        app.openMenu()
        app.buttons["menu.settings"].tap()
        XCTAssertTrue(app.buttons["settings.appearance"].waitForExistence(timeout: 10))
        app.buttons["settings.appearance"].tap()
        XCTAssertTrue(app.buttons["settings.swatch.forest"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings.swatch.forest"].isSelected, "saved across restarts")
    }

    // UI-S07-A02: the sort menu has a Sorting header and its own After Queueing section; unset means
    // Go to Next Photo.
    func testUIS07A02_sortMenuHeaderAndNextByDefault() {
        let app = launch()
        let sort = app.buttons["gallery.sort"]
        XCTAssertTrue(sort.waitForExistence(timeout: 10))
        sort.tap()
        XCTAssertTrue(app.staticTexts["Sorting"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["After Queueing"].exists, "moved to Settings (S07-A40)")
        for id in ["sort.newest", "sort.oldest", "sort.largest", "sort.smallest"] {
            XCTAssertTrue(app.buttons[id].exists, id)
        }
        app.buttons["sort.newest"].tap()
        let photo = open(app, index: 2)
        waitForValue(photo, prefix: "3 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "4 of 240")
    }

    // UI-S07-A03: back chevron and Undo on top; one icon row Remove, Favorite, Skip with 44 pt targets
    // between the photo and the filmstrip; Back restores the grid with the photo in view.
    func testUIS07A03_viewerLayoutAndBackRestoresGrid() {
        let app = launch()
        let photo = open(app, index: 9)
        waitForValue(photo, prefix: "10 of 240")
        let back = app.buttons["viewer.close"]
        let undo = app.buttons["action.undo"]
        let remove = app.buttons["action.queue"]
        let favorite = app.buttons["action.favorite"]
        let skip = app.buttons["action.skip"]
        let strip = element(app, "viewer.filmstrip")
        XCTAssertEqual(back.label, "Back to Gallery", "named after the renamed gallery (S07-A36)")
        XCTAssertEqual(remove.label, "Queue for deletion")
        XCTAssertEqual(favorite.label, "Favorite")
        XCTAssertEqual(skip.label, "Skip")
        XCTAssertLessThan(undo.frame.maxY, photo.frame.minY + 1, "Undo is in the top bar")
        XCTAssertTrue(element(app, "viewer.date").exists)
        for button in [back, undo, remove, favorite, skip] {
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, button.identifier)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, button.identifier)
        }
        XCTAssertLessThan(remove.frame.maxX, favorite.frame.minX, "trash, then heart")
        XCTAssertLessThan(favorite.frame.maxX, skip.frame.minX, "then arrow")
        XCTAssertEqual(remove.frame.midY, skip.frame.midY, accuracy: 1, "one row")
        XCTAssertLessThanOrEqual(photo.frame.maxY, remove.frame.minY + 1, "photo above the row")
        XCTAssertGreaterThanOrEqual(strip.frame.minY, remove.frame.maxY - 1, "filmstrip below the row")

        back.tap()
        let tenth = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 9)
        XCTAssertTrue(tenth.waitForExistence(timeout: 10))
        XCTAssertTrue(tenth.isHittable, "the shown photo is in view")
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Newest First", "sort kept")
    }

    // UI-S07-A04 r3: left queues, right skips, up favorites, down returns to the grid unchanged; taps on
    // the halves move to the neighbors and change nothing; a double tap zooms without moving.
    func testUIS07A04_swipeAndTapMapping() {
        let app = launch()
        let photo = open(app, index: 0)
        waitForValue(photo, prefix: "1 of 240")
        swipe(photo, dx: 0, dy: -200)
        waitForValue(photo, prefix: "2 of 240")
        XCTAssertTrue(app.buttons["action.undo"].isEnabled, "the favorite is undoable")
        swipe(photo, dx: 160, dy: 0)
        waitForValue(photo, prefix: "3 of 240")
        swipe(photo, dx: -180, dy: 0)
        waitForValue(photo, prefix: "4 of 240")
        XCTAssertEqual(app.buttons["queue.badge"].label, "Queued for deletion: 1")

        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        waitForValue(photo, prefix: "3 of 240")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        waitForValue(photo, prefix: "4 of 240")
        XCTAssertEqual(app.buttons["queue.badge"].label, "Queued for deletion: 1", "taps change nothing")
        XCTAssertFalse(element(app, "viewer.reviewed").exists)

        photo.doubleTap()
        waitForValue(photo, prefix: "4 of 240, 200 percent")
        photo.doubleTap()
        waitForValue(photo, prefix: "4 of 240, 100 percent")

        swipe(photo, dx: 0, dy: 220)
        XCTAssertTrue(element(app, "gallery.grid").waitForExistence(timeout: 10), "down returns to the grid")
        let fourth = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 3)
        XCTAssertTrue(fourth.isHittable, "the photo is visible")
        _ = open(app, index: 3)
        XCTAssertFalse(element(app, "viewer.reviewed").exists, "the photo shown at the down swipe is unchanged")
        XCTAssertFalse(element(app, "viewer.queued").exists)
    }

    // UI-S07-A04: at the first photo a tap on the left half stays put.
    func testUIS07A04_tapAtTheFirstPhotoStays() {
        let app = launch()
        let photo = open(app, index: 0)
        waitForValue(photo, prefix: "1 of 240")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        sleep(1)
        waitForValue(photo, prefix: "1 of 240")
    }

    // UI-S07-A11: the heart fills for a Favorite and the trash for a queued photo, both at once, with the
    // selected state for VoiceOver; navigation and Undo refresh them.
    func testUIS07A11_actionButtonsShowThePhotoState() {
        let app = launch()
        // The fixture's photo numbered 2 starts as a Favorite.
        let photo = open(app, index: 2)
        waitForValue(photo, prefix: "3 of 240")
        let heart = app.buttons["action.favorite"]
        let trash = app.buttons["action.queue"]
        XCTAssertTrue(heart.isSelected, "already a Favorite in Photos")
        XCTAssertFalse(trash.isSelected)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        waitForValue(photo, prefix: "4 of 240")
        XCTAssertFalse(heart.isSelected, "refreshed on navigation")

        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        waitForValue(photo, prefix: "3 of 240")
        trash.tap()
        waitForValue(photo, prefix: "4 of 240")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        waitForValue(photo, prefix: "3 of 240")
        XCTAssertTrue(trash.isSelected, "queued")
        XCTAssertTrue(heart.isSelected, "and a Favorite, both at once")
        XCTAssertTrue(element(app, "viewer.queued").exists, "the top badge stays")

        app.buttons["action.undo"].tap()
        waitForValue(photo, prefix: "3 of 240")
        XCTAssertFalse(trash.isSelected, "Undo empties the trash")
        XCTAssertTrue(heart.isSelected)
    }

    // UI-S07-A05 / A06: Remove animates and advances exactly once; after Remove, Skip, Favorite and Undo
    // the viewer and filmstrip stay usable (tile images are an owner visual check).
    func testUIS07A05_removeAdvancesOnceAndFilmstripStaysUsable() {
        let app = launch()
        let photo = open(app, index: 5)
        waitForValue(photo, prefix: "6 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "7 of 240")
        sleep(1)
        waitForValue(photo, prefix: "7 of 240")
        app.buttons["action.favorite"].tap()
        waitForValue(photo, prefix: "8 of 240")
        app.buttons["action.undo"].tap()
        waitForValue(photo, prefix: "7 of 240")
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "8 of 240")
        let strip = element(app, "viewer.filmstrip")
        XCTAssertEqual(strip.value as? String, "8 of 240")
        strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 46, dy: 0)).tap()
        waitForValue(photo, prefix: "9 of 240")
    }

    // UI-S07-A07 / A08: minus then checkbox at the right of each row, acting independently; Delete
    // Selected (0) is disabled; the totals live in Analytics. The missing dividers are an owner visual check.
    func testUIS07A07_queueRowsAndStatisticsInSettings() {
        let app = launch()
        let photo = open(app, index: 3)
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "5 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "6 of 240")
        app.buttons["queue.badge"].tap()
        let rows = app.descendants(matching: .any).matching(identifier: "queue.row")
        XCTAssertTrue(rows.element(boundBy: 1).waitForExistence(timeout: 10))
        let delete = app.buttons["queue.deleteSelected"]
        waitForLabel(delete, "Delete Selected (2)")
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "no statistics on the queue screen")

        let first = rows.element(boundBy: 0)
        let remove = first.buttons["queue.remove"]
        let check = first.buttons["queue.select"]
        XCTAssertEqual(remove.label, "Remove from queue")
        XCTAssertGreaterThanOrEqual(remove.frame.width, 44)
        XCTAssertGreaterThanOrEqual(remove.frame.height, 44)
        XCTAssertLessThan(remove.frame.maxX, check.frame.minX + 1, "minus immediately left of the checkbox")
        XCTAssertGreaterThan(check.frame.maxX, first.frame.maxX - 60, "checkbox at the far right")

        check.tap()
        waitForLabel(delete, "Delete Selected (1)")
        XCTAssertEqual(rows.count, 2, "deselecting keeps the row")
        rows.element(boundBy: 1).buttons["queue.remove"].tap()
        XCTAssertEqual(rows.count, 1, "the minus removes the row")
        waitForLabel(delete, "Delete Selected (0)")
        XCTAssertFalse(delete.isEnabled)
        rows.element(boundBy: 0).buttons["queue.select"].tap()
        waitForLabel(delete, "Delete Selected (1)")
        delete.tap()
        XCTAssertTrue(app.staticTexts["queue.deletedMessage"].waitForExistence(timeout: 10))
        app.buttons["queue.close"].tap()
        app.buttons["viewer.close"].tap()

        app.openMenu()
        app.buttons["menu.profile"].tap()
        app.buttons["profile.analytics"].tap()
        let deleted = element(app, "analytics.deleted")
        XCTAssertTrue(deleted.waitForExistence(timeout: 10))
        XCTAssertEqual(deleted.label, "1", "only the confirmed deletion counts")
        XCTAssertTrue(element(app, "analytics.estimate").exists)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(element(app, "profile.screen").waitForExistence(timeout: 10), "Back returns to Profile")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10))
    }

    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    // UI-S07-A09: the header keeps its controls on one row with a one-line count; with a queue the badge
    // stays reachable. (The 23,117-photo and 100+ queue cases are owner device checks.)
    func testUIS07A09_headerKeepsCountsOnOneLine() {
        let app = launch()
        let progress = element(app, "progress.button")
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        let menu = app.buttons["gallery.menu"]
        XCTAssertEqual(progress.frame.midY, menu.frame.midY, accuracy: 2, "one row")
        XCTAssertLessThan(progress.frame.height, 60, "the count did not wrap")
        XCTAssertEqual(progress.label, "240 photos in this view", "VoiceOver reads the exact count (S07-A63)")
        let photo = open(app, index: 0)
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "2 of 240")
        app.buttons["viewer.close"].tap()
        let badge = app.buttons["queue.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(badge.frame.width, 44)
        XCTAssertEqual(badge.frame.midY, menu.frame.midY, accuracy: 2, "still one row")
        XCTAssertTrue(menu.isHittable)
    }

    // UI-S07-A13: the filmstrip's VoiceOver value says a photo is queued; after scrubbing away and back
    // the queued photo still says so, and Undo clears it. (The dot itself is an owner visual check.)
    func testUIS07A13_filmstripMarksTheQueuedPhotoThroughScrubAndUndo() {
        let app = launch()
        let photo = open(app, index: 4)
        waitForValue(photo, prefix: "5 of 240")
        let strip = element(app, "viewer.filmstrip")
        XCTAssertEqual(strip.value as? String, "5 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "6 of 240")
        XCTAssertEqual(strip.value as? String, "6 of 240")

        let center = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.2, thenDragTo: center.withOffset(CGVector(dx: -46 * 3, dy: 0)))
        waitForValue(photo, prefix: "9 of 240")
        center.press(forDuration: 0.2, thenDragTo: center.withOffset(CGVector(dx: 46 * 4, dy: 0)))
        waitForValue(photo, prefix: "5 of 240")
        XCTAssertEqual(strip.value as? String, "5 of 240, Queued for deletion")

        app.buttons["action.undo"].tap()
        waitForValue(photo, prefix: "5 of 240")
        XCTAssertEqual(strip.value as? String, "5 of 240", "Undo clears the mark")
    }

    // UI-S07-A14 / A15: the guide on the first photo blocks a swipe and returns to the same photo; the tap
    // hint shows on the next opening; both stay dismissed after a relaunch; Help brings the guide back (S07 r6).
    func testUIS07A14_gestureGuideTapHintAndSettings() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", "full", "-UITestResetState",
            "-UITestGestureGuide",
        ]
        app.launch()
        let photo = open(app, index: 4)
        let gotIt = app.buttons["guide.gotIt"]
        XCTAssertTrue(gotIt.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "guide.overlay").exists)
        XCTAssertFalse(element(app, "tapHint").exists, "never together with the guide")
        // A swipe over the guide changes nothing.
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
        center.press(forDuration: 0.05, thenDragTo: center.withOffset(CGVector(dx: -250, dy: 0)))
        XCTAssertFalse(app.buttons["queue.badge"].exists, "nothing was queued")
        gotIt.tap()
        XCTAssertFalse(gotIt.waitForExistence(timeout: 1))
        waitForValue(photo, prefix: "5 of 240")

        app.buttons["viewer.close"].tap()
        _ = open(app, index: 4)
        XCTAssertTrue(element(app, "tapHint").waitForExistence(timeout: 5))
        XCTAssertFalse(gotIt.exists)
        app.buttons["tapHint.close"].tap()
        XCTAssertFalse(element(app, "tapHint").waitForExistence(timeout: 1))

        app.terminate()
        app.launchArguments.removeAll { $0 == "-UITestResetState" }
        app.launch()
        _ = open(app, index: 4)
        XCTAssertFalse(gotIt.waitForExistence(timeout: 2), "dismissed across a relaunch")
        XCTAssertFalse(element(app, "tapHint").exists)

        app.buttons["viewer.close"].tap()
        element(app, "gallery.menu").tap()
        element(app, "menu.help").tap()
        element(app, "help.showGuide").tap()
        // The first photo of the gallery opens at once with the guide (S07-A53).
        XCTAssertTrue(gotIt.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "viewer.image").exists)
    }

    // UI-S07-A16 to A18: Help is third in the menu; the practice runs the six steps with real gestures on
    // demo photos and returns to the grid as it was; nothing real is queued; Done exits at any step.
    func testUIS07A16_helpPracticeRunsSixStepsAndLeavesNothingBehind() {
        let app = launch()
        let thumbnails = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
        XCTAssertTrue(thumbnails.element(boundBy: 0).waitForExistence(timeout: 10))
        app.swipeUp()
        let firstVisible = thumbnails.element(boundBy: 0).label

        element(app, "gallery.menu").tap()
        XCTAssertTrue(app.buttons["menu.help"].waitForExistence(timeout: 5))
        XCTAssertLessThan(app.buttons["menu.settings"].frame.minY, app.buttons["menu.help"].frame.minY)
        app.buttons["menu.help"].tap()
        XCTAssertTrue(app.buttons["help.showGuide"].waitForExistence(timeout: 5))
        app.buttons["help.practice"].tap()

        let instruction = element(app, "practice.instruction")
        XCTAssertTrue(instruction.waitForExistence(timeout: 10))
        let photo = element(app, "viewer.image")
        func step(_ key: String) { XCTAssertTrue(instruction.label.contains(key), instruction.label) }
        step("Tap the left or right side")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        sleep(1)
        step("Swipe left")
        photo.swipeLeft()
        sleep(1)
        step("Tap Undo")
        app.buttons["action.undo"].tap()
        sleep(1)
        step("Swipe right")
        photo.swipeRight()
        sleep(1)
        step("Swipe up")
        photo.swipeUp()
        sleep(2)
        step("Swipe down")
        photo.swipeDown()

        XCTAssertTrue(element(app, "gallery.menu").waitForExistence(timeout: 10), "back on the grid")
        XCTAssertFalse(element(app, "practice.screen").exists)
        XCTAssertFalse(app.buttons["queue.badge"].exists, "nothing real was queued")
        XCTAssertEqual(thumbnails.element(boundBy: 0).label, firstVisible, "the same scroll position")

        // Done exits at any step.
        element(app, "gallery.menu").tap()
        app.buttons["menu.help"].tap()
        app.buttons["help.practice"].tap()
        XCTAssertTrue(app.buttons["practice.done"].waitForExistence(timeout: 10))
        app.buttons["practice.done"].tap()
        XCTAssertTrue(element(app, "gallery.menu").waitForExistence(timeout: 10))
    }

    // UI-S07-A16: without Photos access, the access screen still opens the practice.
    func testUIS07A16_helpWorksWithoutPhotosAccess() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", "denied", "-UITestResetState",
        ]
        app.launch()
        let help = app.buttons["access.help"]
        XCTAssertTrue(help.waitForExistence(timeout: 10))
        help.tap()
        XCTAssertTrue(element(app, "practice.instruction").waitForExistence(timeout: 10))
        app.buttons["practice.done"].tap()
        XCTAssertTrue(help.waitForExistence(timeout: 10), "back on the access screen")
    }

    // UI-S07-A24: the filled trash button takes the shown photo out of the queue and stays; a left swipe on
    // a queued photo leaves it queued.
    func testUIS07A24_filledTrashUnqueuesWhileLeftSwipeKeepsQueued() {
        let app = launch()
        let photo = open(app, index: 2)
        waitForValue(photo, prefix: "3 of 240")
        let trash = app.buttons["action.queue"]
        trash.tap()
        waitForValue(photo, prefix: "4 of 240")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        waitForValue(photo, prefix: "3 of 240")
        XCTAssertTrue(trash.isSelected, "filled on the queued photo")

        swipe(photo, dx: -200, dy: 0)
        sleep(1)
        waitForValue(photo, prefix: "3 of 240")
        XCTAssertTrue(trash.isSelected, "the left swipe left it queued")
        XCTAssertEqual(trash.label, "Remove from deletion queue")
        XCTAssertTrue(app.buttons["queue.badge"].exists)

        trash.tap()
        sleep(1)
        waitForValue(photo, prefix: "3 of 240")
        XCTAssertFalse(trash.isSelected, "outlined again: out of the queue")
        XCTAssertFalse(app.buttons["queue.badge"].exists, "the queue count dropped")
        XCTAssertEqual(trash.label, "Queue for deletion")
    }

    // UI-S07-A25 / A27 / A61: the hint text toggle is in Help › Swipe Hints, On by default, turns off, and stays
    // off after a relaunch; each color row has six swatches on one line with names.
    func testUIS07A25_hintToggleSurvivesRelaunchAndColorRowsFitOneLine() {
        var app = launch()
        app.openMenu()
        app.buttons["menu.help"].tap()
        let toggle = app.switches["settings.swipeHintText"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertEqual(toggle.label, "Show hint text")
        XCTAssertTrue(app.staticTexts["Swipe Hints"].exists || app.staticTexts["SWIPE HINTS"].exists, "the section title")
        XCTAssertEqual(toggle.value as? String, "1", "On by default")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        // The colors stay one level down, on Settings › Appearance (S07-A49).
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openMenu()
        app.buttons["menu.settings"].tap()
        XCTAssertFalse(app.switches["settings.swipeHintText"].exists, "no longer in Settings")
        app.buttons["settings.appearance"].tap()
        for role in ["text", "favorite", "delete", "skip"] {
            let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings.swatch.\(role).")).element(boundBy: 0)
            app.swipeUp()
            XCTAssertTrue(first.waitForExistence(timeout: 5), role)
        }
        let deleteRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings.swatch.delete."))
        XCTAssertEqual(deleteRow.count, 6)
        let y = deleteRow.element(boundBy: 0).frame.midY
        for index in 1..<6 {
            XCTAssertEqual(deleteRow.element(boundBy: index).frame.midY, y, accuracy: 1, "one line")
            XCTAssertGreaterThanOrEqual(deleteRow.element(boundBy: index).frame.width, 44)
        }
        app.buttons["settings.swatch.delete.red"].tap()
        XCTAssertTrue(app.buttons["settings.swatch.delete.red"].isSelected)
        XCTAssertEqual(app.buttons["settings.swatch.delete.red"].label, "Red")

        app.terminate()
        app = launch(reset: false)
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10))
        app.openMenu()
        app.buttons["menu.help"].tap()
        XCTAssertTrue(app.switches["settings.swipeHintText"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.switches["settings.swipeHintText"].value as? String, "0", "kept after a relaunch")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openMenu()
        app.buttons["menu.settings"].tap()
        app.buttons["settings.appearance"].tap()
        app.swipeUp()
        XCTAssertTrue(app.buttons["settings.swatch.delete.red"].isSelected, "the color is kept too")
    }

    // UI-S07-A30/A31: Profile is the fourth menu item; the storage estimate starts only on request; Reset App
    // Data asks first, Cancel keeps everything, Reset returns to the gallery with first-launch defaults.
    func testUIS07A31_profileEstimateAndResetConfirmationAndCancel() {
        let app = launch()
        // Some state to reset: one queued photo, oldest first.
        _ = open(app, index: 1)
        app.buttons["action.queue"].tap()
        app.buttons["viewer.close"].tap()
        let badge = app.buttons["queue.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        app.buttons["gallery.sort"].tap()
        app.buttons["sort.oldest"].tap()
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Oldest First")

        func openProfile() {
            app.openMenu()
            let item = app.buttons["menu.profile"]
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            item.tap()
            XCTAssertTrue(element(app, "profile.screen").waitForExistence(timeout: 10))
        }

        // Reset lives in Analytics (S07-A51); Profile has no storage estimate (S07-A50).
        func openAnalytics() {
            openProfile()
            XCTAssertFalse(app.buttons["profile.storage.start"].exists, "no storage estimate")
            XCTAssertTrue(app.buttons["profile.language"].exists)
            app.buttons["profile.analytics"].tap()
            XCTAssertTrue(element(app, "analytics.screen").waitForExistence(timeout: 10))
        }

        openAnalytics()
        // Cancel leaves everything as it was.
        let reset = app.buttons["analytics.reset"]
        reset.swipeUpUntilHittable(in: app)
        reset.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "deletion queue")).count > 0)
        alert.buttons["Cancel"].tap()
        XCTAssertFalse(alert.exists)
        app.backToGallery()
        XCTAssertTrue(badge.waitForExistence(timeout: 10), "the queue is kept")
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Oldest First", "the sort is kept")

        // Reset: back to the gallery with first-launch defaults.
        openAnalytics()
        reset.swipeUpUntilHittable(in: app)
        reset.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Reset"].tap()
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10), "the gallery")
        XCTAssertFalse(element(app, "profile.screen").exists)
        XCTAssertFalse(badge.exists, "the queue is empty")
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Newest First")
    }

    // UI-S07-A32 to A35: Screenshots › By Similarity with Largest Groups First; a group sort change keeps the
    // same groups; the flat and grouped views each get their own sort back. Fixture: 30 screenshots in
    // similarity groups of 14, 10 and 5 plus one not compared.
    func testUIS07A35_screenshotSimilarityGroupsAndEachViewKeepsItsSort() {
        let app = launch()
        let filters = app.buttons["gallery.filters"]
        let sort = app.buttons["gallery.sort"]
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        sort.tap()
        app.buttons["sort.oldest"].tap()
        XCTAssertEqual(sort.value as? String, "Oldest First")

        filters.tap()
        XCTAssertTrue(app.staticTexts["Media Type"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["filters.grouping.similarity"].exists, "Grouping only with Screenshots")
        app.buttons["filters.media.screenshots"].tap()
        XCTAssertEqual(filters.value as? String, "Screenshots, Off")
        XCTAssertEqual(sort.value as? String, "Oldest First", "the photo sort is kept")
        filters.tap()
        app.buttons["filters.grouping.similarity"].tap()
        XCTAssertEqual(filters.value as? String, "Screenshots, By Similarity")
        XCTAssertEqual(sort.value as? String, "Largest Groups First", "the default group sort")

        let headers = app.descendants(matching: .any).matching(identifier: "gallery.group")
        XCTAssertTrue(headers.firstMatch.waitForExistence(timeout: 10))
        func counts() -> [String] {
            (0..<min(headers.count, 4)).map { headers.element(boundBy: $0).label }
        }
        let largest = counts()
        XCTAssertTrue(largest[0].contains("14 screenshots"), largest[0])
        XCTAssertTrue(largest[1].contains("10 screenshots"), largest[1])
        XCTAssertTrue(largest[2].contains("5 screenshots"), largest[2])

        sort.tap()
        XCTAssertTrue(app.staticTexts["Group Sorting"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["sort.oldest"].exists, "photo sorts are not offered while grouped")
        app.buttons["sort.group.newest"].tap()
        XCTAssertEqual(sort.value as? String, "Newest Groups First")
        XCTAssertEqual(filters.value as? String, "Screenshots, By Similarity", "the filter and grouping stay")
        let newest = counts()
        XCTAssertTrue(newest[0].contains("14 screenshots"), newest[0])
        XCTAssertTrue(newest[1].contains("Not compared"), newest[1])
        XCTAssertEqual(Set(newest), Set(largest), "the same groups in another order")

        // Grouping off: the flat view's sort; on again: the grouped view's sort.
        filters.tap()
        app.buttons["filters.grouping.off"].tap()
        XCTAssertEqual(sort.value as? String, "Oldest First")
        filters.tap()
        app.buttons["filters.grouping.similarity"].tap()
        XCTAssertEqual(sort.value as? String, "Newest Groups First")
        filters.tap()
        app.buttons["filters.media.all"].tap()
        XCTAssertEqual(sort.value as? String, "Oldest First")
        XCTAssertFalse(headers.firstMatch.exists, "All Photos is flat")
        filters.tap()
        app.buttons["filters.media.screenshots"].tap()
        XCTAssertEqual(filters.value as? String, "Screenshots, By Similarity", "the grouping was kept")
        XCTAssertEqual(sort.value as? String, "Newest Groups First")
    }

    // UI-S07-A37: Gallery → Menu → Profile → Analytics; Back returns to Profile, then to the gallery at the
    // same scroll position. The drawer lists Profile, Settings, Help and no Analytics.
    func testUIS07A37_profileAnalyticsAndTheReturnPath() {
        let app = launch()
        let thumbnails = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
        XCTAssertTrue(thumbnails.firstMatch.waitForExistence(timeout: 10))
        element(app, "gallery.grid").swipeUp()
        let marker = thumbnails.element(boundBy: 40)
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        let markerLabel = marker.label
        let markerY = marker.frame.minY

        app.openMenu()
        let profile = app.buttons["menu.profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        XCTAssertLessThan(profile.frame.minY, app.buttons["menu.settings"].frame.minY, "Profile first")
        XCTAssertLessThan(app.buttons["menu.settings"].frame.minY, app.buttons["menu.help"].frame.minY, "Help last")
        XCTAssertFalse(app.buttons["menu.analytics"].exists, "no Analytics entry in the drawer")
        profile.tap()
        XCTAssertTrue(element(app, "profile.screen").waitForExistence(timeout: 10))

        let analytics = app.buttons["profile.analytics"]
        XCTAssertTrue(analytics.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["profile.reset"].exists, "Reset moved to Analytics (S07-A51)")
        analytics.tap()
        XCTAssertTrue(element(app, "analytics.screen").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "analytics.deleted").exists, "the existing Analytics data")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(element(app, "profile.screen").waitForExistence(timeout: 10), "Back returns to Profile")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["gallery.menu"].waitForExistence(timeout: 10), "then to the gallery")
        let back = thumbnails.element(boundBy: 40)
        XCTAssertEqual(back.label, markerLabel)
        XCTAssertEqual(back.frame.minY, markerY, accuracy: 1, "at the same scroll position")
    }

    // UI-S07-A36: with 10,000 synthetic photos (a five-digit remaining count, compact if needed) and a
    // three-digit queue, the header is one row on an iPhone 13-width simulator: menu and title at the left, then
    // Progress, queue, Filters and Sort, all on screen and tappable, in English and in Ukrainian.
    func testUIS07A36_headerFitsOneRowWithAThreeDigitQueue() {
        for language in ["en", "uk"] {
            let app = XCUIApplication()
            app.launchArguments += [
                "-AppleLanguages", "(\(language))", "-AppleLocale", language == "uk" ? "uk_UA" : "en_US",
                "-UITestScenario", "large", "-UITestResetState", "-UITestQueueCount", "120",
            ]
            app.launch()
            let menu = app.buttons["gallery.menu"]
            XCTAssertTrue(menu.waitForExistence(timeout: 30))
            let badge = app.buttons["queue.badge"]
            XCTAssertTrue(badge.waitForExistence(timeout: 10))
            XCTAssertTrue(badge.label.hasSuffix("120"), badge.label)
            let title = app.staticTexts[language == "uk" ? "Галерея" : "Gallery"]
            XCTAssertTrue(title.exists, "the renamed title")
            // S07-A58: Progress, an icon-only Filters, Sort, then the trash with its count.
            let filters = app.buttons["gallery.filters"]
            XCTAssertEqual(filters.frame.width, 44, accuracy: 1, "\(language) Filters is icon-only")
            XCTAssertEqual(filters.label, language == "uk" ? "Фільтри" : "Filters", "the VoiceOver label is kept")
            let ordered = [
                menu, title, element(app, "progress.button"), filters, app.buttons["gallery.sort"], badge,
            ]
            let window = app.windows.firstMatch.frame
            for (index, control) in ordered.enumerated() {
                XCTAssertTrue(control.isHittable, "\(language) \(index) on screen")
                XCTAssertLessThanOrEqual(control.frame.maxX, window.maxX, "\(language) \(index) inside the width")
                XCTAssertEqual(control.frame.midY, menu.frame.midY, accuracy: 4, "\(language) \(index) one row")
                if index > 0 {
                    XCTAssertGreaterThanOrEqual(
                        control.frame.minX, ordered[index - 1].frame.maxX - 1, "\(language) order at \(index)")
                }
                if index != 1 { XCTAssertGreaterThanOrEqual(control.frame.width, 44, "\(language) \(index) target") }
            }
            XCTAssertLessThan(menu.frame.minX, 20, "far left")
            app.terminate()
        }
    }

    // UI-S07-A60: English until chosen; Profile › Language switches to Ukrainian at once, without a restart, on
    // every screen, and the choice survives a relaunch. Back to English the same way.
    func testUIS07A60_languageSwitchesLiveAndPersists() {
        var app = launch()
        XCTAssertTrue(app.staticTexts["Gallery"].waitForExistence(timeout: 10), "English by default")
        app.openMenu()
        app.buttons["menu.profile"].tap()
        let languageRow = app.buttons["profile.language"]
        XCTAssertTrue(languageRow.waitForExistence(timeout: 5))
        XCTAssertTrue(languageRow.label.contains("English"))
        languageRow.tap()
        let ukrainian = app.buttons["language.uk"]
        XCTAssertTrue(ukrainian.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["language.en"].isSelected)
        ukrainian.tap()
        XCTAssertTrue(ukrainian.isSelected, "a checkmark beside the choice")
        XCTAssertTrue(app.navigationBars["Мова"].waitForExistence(timeout: 5), "this page changes at once")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Профіль"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Галерея"].waitForExistence(timeout: 5), "the gallery too")
        XCTAssertTrue(element(app, "progress.button").label.contains("фотограф"), "plural counts too")

        app.terminate()
        app = launch(reset: false)
        XCTAssertTrue(app.staticTexts["Галерея"].waitForExistence(timeout: 10), "kept after a relaunch")
        app.openMenu()
        app.buttons["menu.settings"].tap()
        XCTAssertTrue(app.staticTexts["Вибери, яке фото відкриється після позначення на видалення."].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["afterQueue.next"].isSelected, "Next Photo by default")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.openMenu()
        app.buttons["menu.profile"].tap()
        app.buttons["profile.language"].tap()
        app.buttons["language.en"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Gallery"].waitForExistence(timeout: 5))
    }

    private func launchQueued(_ count: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", "full", "-UITestResetState",
            "-UITestQueueCount", String(count),
        ]
        app.launch()
        return app
    }

    // UI-S07-A67: with 120 queued photos, Cancel unchecks every row (offscreen ones too), closes, keeps the queue
    // and its count; reopening shows Delete Selected disabled at 0. Close keeps a checked row.
    func testUIS07A67_cancelClearsEveryCheckboxAndCloseKeepsThem() {
        let app = launchQueued(120)
        let badge = app.buttons["queue.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 30))
        badge.tap()
        let delete = app.buttons["queue.deleteSelected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label == %@", "Delete Selected (120)"), evaluatedWith: delete)
        waitForExpectations(timeout: 20)
        let cancel = app.buttons["queue.cancel"]
        XCTAssertGreaterThan(cancel.frame.minX, delete.frame.maxX - 1, "Cancel is right of Delete Selected")
        XCTAssertGreaterThan(delete.frame.width, cancel.frame.width, "Delete Selected stays primary")
        cancel.tap()
        XCTAssertFalse(delete.waitForExistence(timeout: 2), "the screen closed")
        XCTAssertTrue(badge.label.hasSuffix("120"), "the queue keeps every photo")

        badge.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label == %@", "Delete Selected (0)"), evaluatedWith: delete)
        waitForExpectations(timeout: 20)
        XCTAssertFalse(delete.isEnabled)
        let list = element(app, "queue.list")
        for _ in 0..<12 { list.swipeUp() }
        let boxes = app.buttons.matching(identifier: "queue.select")
        XCTAssertEqual(boxes.element(boundBy: boxes.count - 1).value as? String, "Not selected", "offscreen rows too")

        boxes.element(boundBy: 0).tap()
        XCTAssertEqual(delete.label, "Delete Selected (1)")
        app.buttons["queue.done"].tap()
        badge.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "label == %@", "Delete Selected (1)"), evaluatedWith: delete)
        waitForExpectations(timeout: 20)
    }

    // UI-S07-A68: rows show size and date, the preview toggles both checkbox states and returns, and the gallery
    // icon opens that exact photo, in All Photos when the scope hides it.
    func testUIS07A68_rowsPreviewAndGalleryShortcut() {
        let app = launchQueued(12)
        app.openMenu()
        app.buttons["menu.settings"].tap()
        app.segmentedControls.buttons["Latest"].tap()
        let input = app.textFields["progress.scope.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("3")
        app.buttons["progress.scope.apply"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.closeMenuIfOpen()

        let badge = app.buttons["queue.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        badge.tap()
        let rows = app.descendants(matching: .any).matching(identifier: "queue.row")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "queue.size").waitForExistence(timeout: 10), "size instead of a title")
        XCTAssertTrue(element(app, "queue.date").waitForExistence(timeout: 10), "date instead of a title")

        let delete = app.buttons["queue.deleteSelected"]
        expectation(for: NSPredicate(format: "label == %@", "Delete Selected (12)"), evaluatedWith: delete)
        waitForExpectations(timeout: 20)
        rows.element(boundBy: 0).descendants(matching: .any).matching(identifier: "gallery.thumbnail").firstMatch.tap()
        var trash = app.buttons["queue.preview.trash"]
        XCTAssertTrue(trash.waitForExistence(timeout: 10))
        XCTAssertTrue(trash.isSelected, "filled while checked")
        trash.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        XCTAssertEqual(delete.label, "Delete Selected (11)")
        rows.element(boundBy: 0).descendants(matching: .any).matching(identifier: "gallery.thumbnail").firstMatch.tap()
        trash = app.buttons["queue.preview.trash"]
        XCTAssertTrue(trash.waitForExistence(timeout: 10))
        XCTAssertFalse(trash.isSelected, "outlined while unchecked")
        trash.tap()
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        XCTAssertEqual(delete.label, "Delete Selected (12)")

        // Row 11 (photo 11) is outside Latest 3: All Photos opens on it.
        let list = element(app, "queue.list")
        list.swipeUp()
        let shortcuts = app.buttons.matching(identifier: "queue.showInGallery")
        shortcuts.element(boundBy: shortcuts.count - 2).tap()
        let photo = element(app, "viewer.image")
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "11 of 240"), evaluatedWith: photo)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(badge.label.hasSuffix("12"), "the queue is kept")
    }

    // UI-S07-A65: Back from a drawer page returns to the gallery at its scroll position with the drawer open;
    // nested pages go back one level first.
    func testUIS07A65_backFromADrawerPageReturnsToTheOpenDrawer() {
        let app = launch()
        let grid = element(app, "gallery.grid")
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        grid.swipeUp()
        grid.swipeUp()
        let firstShown = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").firstMatch.label

        app.openMenu()
        app.buttons["menu.settings"].tap()
        app.buttons["settings.appearance"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(element(app, "settings.screen").waitForExistence(timeout: 5), "Appearance → Settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["menu.settings"].waitForExistence(timeout: 5), "the drawer is open again")
        XCTAssertTrue(app.buttons["menu.settings"].isHittable)

        app.buttons["menu.profile"].tap()
        app.buttons["profile.analytics"].tap()
        XCTAssertTrue(element(app, "analytics.screen").waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(element(app, "profile.screen").waitForExistence(timeout: 5), "Analytics → Profile")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["menu.profile"].waitForExistence(timeout: 5), "then the open drawer")
        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").firstMatch.label, firstShown,
            "the gallery kept its scroll position")
    }

    // UI-S07-A66: the metadata row sits above the photo, and there is no button to open Apple Photos.
    func testUIS07A66_metadataAboveThePhotoWithoutTheGridButton() {
        let app = launch()
        let photo = open(app, index: 0)
        let size = element(app, "viewer.size")
        XCTAssertTrue(size.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(size.frame.maxY, photo.frame.minY + 1, "above the photo")
        XCTAssertLessThanOrEqual(element(app, "viewer.date").frame.maxY, photo.frame.minY + 1)
        XCTAssertLessThan(size.frame.minX, element(app, "viewer.date").frame.minX, "size left, date right")
        XCTAssertFalse(app.buttons["viewer.grid"].exists, "no documented way to open Apple Photos")
        app.buttons["viewer.close"].tap()
        XCTAssertTrue(element(app, "gallery.grid").waitForExistence(timeout: 5), "Back returns to the Gallery")
    }
}

private extension XCUIElement {
    /// Scrolls the app until this element can be tapped (the reset button is at the bottom of Profile).
    func swipeUpUntilHittable(in app: XCUIApplication, attempts: Int = 6) {
        var left = attempts
        while !(exists && isHittable), left > 0 {
            app.swipeUp()
            left -= 1
        }
    }
}

/// Drawer navigation shared by the UI suites (S07-A65): Back from a page opened in the drawer leaves the drawer
/// open over the gallery.
extension XCUIApplication {
    /// Opens the side menu unless Back already left it open.
    func openMenu() {
        if !buttons["menu.settings"].isHittable { buttons["gallery.menu"].tap() }
        _ = buttons["menu.settings"].waitForExistence(timeout: 5)
    }

    /// Closes the drawer by tapping outside its panel, when it is open.
    func closeMenuIfOpen() {
        guard descendants(matching: .any)["menu.dismiss"].exists, buttons["menu.settings"].isHittable else { return }
        coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        _ = buttons["gallery.menu"].waitForExistence(timeout: 5)
    }

    /// Goes back through every pushed page to the gallery and closes the drawer that Back reopens.
    func backToGallery() {
        var attempts = 4
        while navigationBars.buttons.element(boundBy: 0).exists, !buttons["menu.settings"].isHittable,
            !buttons["gallery.menu"].isHittable, attempts > 0
        {
            navigationBars.buttons.element(boundBy: 0).tap()
            attempts -= 1
        }
        closeMenuIfOpen()
    }
}
