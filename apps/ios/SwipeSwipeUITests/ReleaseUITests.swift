import XCTest

/// UI scenarios for S06 r1. Run only in GitHub CI (./scripts/check ci), on the Debug-only synthetic
/// scenarios `full`, `mixed` (every fifth photo cloud-only) and `large` (10,000 photos). They are
/// simulator proxies: device-only evidence (network capture online and offline, VoiceOver speech,
/// Instruments on iPhone 13, license and owner PR approval) stays manual and is not replaced by them.
final class ReleaseUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = [], scenario: String = "full", reset: Bool = true)
        -> XCUIApplication
    {
        let app = configured(scenario: scenario, reset: reset)
        app.launchArguments += extra
        app.launch()
        return app
    }

    private func configured(scenario: String, reset: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-UITestScenario", scenario,
        ]
        if reset { app.launchArguments.append("-UITestResetState") }
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func open(_ app: XCUIApplication, index: Int) -> XCUIElement {
        let thumbnail = thumbnails(app).element(boundBy: index)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        thumbnail.tap()
        let photo = element(app, "viewer.image")
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        return photo
    }

    private static let grouping: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        return formatter
    }()

    private func grouped(_ number: Int) -> String {
        Self.grouping.string(from: NSNumber(value: number)) ?? String(number)
    }

    /// The 1-based position from a viewer value such as "1,234 of 10,000, …"; 0 if unreadable.
    private func position(_ photo: XCUIElement) -> Int {
        expectation(for: NSPredicate(format: "value CONTAINS %@", " of 10,000"), evaluatedWith: photo)
        waitForExpectations(timeout: 10)
        let value = (photo.value as? String) ?? ""
        let head = value.components(separatedBy: " of ").first ?? ""
        return Self.grouping.number(from: head)?.intValue ?? 0
    }

    private func thumbnails(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "gallery.thumbnail")
    }

    private func waitForValue(_ element: XCUIElement, prefix: String, timeout: TimeInterval = 10) {
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", prefix), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    private static let largestText = [
        "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
    ]

    private func assertNamedTarget(_ element: XCUIElement, _ name: String, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), name, line: line)
        XCTAssertFalse(element.label.isEmpty, "\(name) has a name", line: line)
        XCTAssertGreaterThanOrEqual(element.frame.width, 44, "\(name) width", line: line)
        XCTAssertGreaterThanOrEqual(element.frame.height, 44, "\(name) height", line: line)
        XCTAssertTrue(element.isHittable, "\(name) is on screen and not covered", line: line)
    }

    // UI-S06-A02: at the largest accessibility text size every core control keeps its name and a 44 pt
    // target, thumbnails are named, and the actions still work.
    func testUIS06A02_largestTextKeepsCoreControlsNamedAndUsable() {
        let app = launch(Self.largestText)
        assertNamedTarget(app.buttons["progress.button"], "progress")
        assertNamedTarget(app.buttons["gallery.sort"], "sort")
        let thumbnail = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 0)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        XCTAssertFalse(thumbnail.label.isEmpty, "thumbnails are named by date")
        thumbnail.tap()
        for id in ["viewer.close", "action.undo", "action.queue", "action.skip", "action.favorite"] {
            assertNamedTarget(app.buttons[id], id)
        }
        XCTAssertEqual(app.buttons["action.skip"].label, "Skip")
        XCTAssertEqual(app.buttons["action.favorite"].label, "Favorite")
        app.buttons["action.skip"].tap()
        let photo = app.descendants(matching: .any)["viewer.image"]
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "2 of 240"), evaluatedWith: photo)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["action.undo"].isEnabled)
    }

    // UI-S06-A02: with right-to-left layout forced, the filmstrip keeps its pinned left-to-right
    // direction: dragging left still moves forward, as on any other layout.
    func testUIS06A02_rightToLeftKeepsFilmstripDirection() {
        let app = launch(["-AppleTextDirection", "YES", "-NSForceRightToLeftWritingDirection", "YES"])
        let thumbnail = app.descendants(matching: .any).matching(identifier: "gallery.thumbnail").element(boundBy: 0)
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 10))
        thumbnail.tap()
        let strip = app.descendants(matching: .any)["viewer.filmstrip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 10))
        let center = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.press(forDuration: 0.2, thenDragTo: center.withOffset(CGVector(dx: -138, dy: 0)))
        let photo = app.descendants(matching: .any)["viewer.image"]
        expectation(for: NSPredicate(format: "value BEGINSWITH %@", "4 of 240"), evaluatedWith: photo)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(strip.value as? String, "4 of 240")
    }

    // UI-S06-A01 (simulator proxy): the app never downloads, so offline every cloud-only photo is
    // "not on this iPhone". With cloud-only photos present, browsing, favoriting, queueing, deleting,
    // the unavailable filter and Progress all stay usable. Network capture stays on iPhone 13.
    func testUIS06A01_coreFlowStaysUsableWithCloudOnlyPhotos() {
        let app = launch(scenario: "mixed")
        XCTAssertTrue(element(app, "gallery.grid").waitForExistence(timeout: 10))
        // Photo 4 is cloud-only: explained, never downloaded, and every action still works.
        let photo = open(app, index: 4)
        waitForValue(photo, prefix: "5 of 240")
        let status = element(app, "viewer.status")
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertTrue(status.label.contains("never downloads from iCloud"), status.label)
        XCTAssertTrue(app.buttons["action.favorite"].isEnabled)
        app.buttons["action.favorite"].tap()
        waitForValue(photo, prefix: "6 of 240")
        XCTAssertTrue(app.buttons["action.undo"].isEnabled)
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "7 of 240")

        app.buttons["queue.badge"].tap()
        let delete = app.buttons["queue.deleteSelected"]
        XCTAssertTrue(delete.waitForExistence(timeout: 10))
        delete.tap()
        XCTAssertTrue(app.staticTexts["queue.deletedMessage"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["queue.deletedTotal"].exists, "totals moved to Settings and Progress (S07-A08)")
        app.buttons["queue.done"].tap()
        app.buttons["viewer.close"].tap()

        // Filters › Availability lists the cloud-only photos; the full grid comes back (S07-A32).
        let filters = app.buttons["gallery.filters"]
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        filters.tap()
        app.buttons["filters.availability.unavailable"].tap()
        XCTAssertTrue(element(app, "gallery.unavailableGrid").waitForExistence(timeout: 10))
        filters.tap()
        app.buttons["filters.availability.all"].tap()
        XCTAssertTrue(element(app, "gallery.grid").waitForExistence(timeout: 10))

        app.buttons["progress.button"].tap()
        XCTAssertTrue(element(app, "progress.screen").waitForExistence(timeout: 10))
        XCTAssertEqual(element(app, "progress.deleted").label, "1")
        app.buttons["progress.done"].tap()
    }

    // UI-S06-A03 (simulator proxy): a 10,000-photo synthetic library. Records time to a usable grid,
    // and clock, CPU and memory while scrolling the grid and taking 20 viewer actions, over five
    // iterations. No baseline: CI publishes the numbers; budgets are judged on iPhone 13
    // (docs/quality/PERFORMANCE.md).
    func testUIS06A03_tenThousandPhotoGridAndViewerMetrics() {
        let app = configured(scenario: "large")
        let started = Date()
        app.launch()
        let first = thumbnails(app).element(boundBy: 0)
        XCTAssertTrue(first.waitForExistence(timeout: 30), "the 10,000-photo grid becomes usable")
        let seconds = Date().timeIntervalSince(started)
        let usable = XCTAttachment(
            string: String(format: "first usable grid, 10,000 photos: %.3f s (simulator)", seconds))
        usable.name = "UI-S06-A03 first usable grid"
        usable.lifetime = .keepAlways
        add(usable)

        let grid = element(app, "gallery.grid")
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        let metrics: [XCTMetric] = [
            XCTClockMetric(), XCTCPUMetric(application: app), XCTMemoryMetric(application: app),
        ]
        measure(metrics: metrics, options: options) {
            for _ in 0..<3 { grid.swipeUp(velocity: .fast) }
            for _ in 0..<3 { grid.swipeDown(velocity: .fast) }
            // Flings land anywhere: take the first visible photo and count from its position.
            let photo = open(app, index: 0)
            let start = position(photo)
            XCTAssertGreaterThan(start, 0, "viewer position of 10,000")
            for step in 1...20 {
                app.buttons["action.skip"].tap()
                waitForValue(photo, prefix: "\(grouped(start + step)) of 10,000")
            }
            app.buttons["viewer.close"].tap()
            XCTAssertTrue(grid.waitForExistence(timeout: 10))
        }
    }

    // UI-S06-A04 (simulator proxy): before a release is proposed, one session reaches every earlier
    // stage's surface (grid, sort, filter, viewer, filmstrip, actions, queue, Progress, Review Again) and
    // a relaunch keeps the saved state. License, notices and owner PR approval are recorded, not tested.
    func testUIS06A04_releaseSmokeReachesEveryCoreSurfaceAndKeepsState() {
        var app = launch()
        XCTAssertTrue(element(app, "gallery.grid").waitForExistence(timeout: 10))
        app.buttons["gallery.sort"].tap()
        app.buttons["sort.oldest"].tap()
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Oldest First")
        app.buttons["gallery.sort"].tap()
        app.buttons["sort.newest"].tap()
        XCTAssertEqual(app.buttons["gallery.sort"].value as? String, "Newest First")
        app.buttons["gallery.filters"].tap()
        app.buttons["filters.media.screenshots"].tap()
        app.buttons["gallery.filters"].tap()
        app.buttons["filters.media.all"].tap()
        XCTAssertTrue(element(app, "gallery.grid").waitForExistence(timeout: 10))

        let photo = open(app, index: 0)
        waitForValue(photo, prefix: "1 of 240")
        XCTAssertTrue(element(app, "viewer.filmstrip").exists)
        XCTAssertTrue(element(app, "viewer.date").exists)
        app.buttons["action.skip"].tap()
        waitForValue(photo, prefix: "2 of 240")
        app.buttons["action.queue"].tap()
        waitForValue(photo, prefix: "3 of 240")
        app.buttons["queue.badge"].tap()
        XCTAssertTrue(app.buttons["queue.deleteSelected"].waitForExistence(timeout: 10))
        app.buttons["queue.done"].tap()
        app.buttons["viewer.close"].tap()

        app.buttons["progress.button"].tap()
        XCTAssertTrue(element(app, "progress.screen").waitForExistence(timeout: 10))
        XCTAssertEqual(element(app, "progress.reviewed").label, "1")
        XCTAssertEqual(element(app, "progress.queued").label, "1")
        XCTAssertTrue(app.buttons["progress.reviewAgain"].isEnabled)
        app.buttons["progress.done"].tap()

        app.terminate()
        app = launch(reset: false)
        XCTAssertTrue(app.buttons["gallery.sort"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["queue.badge"].exists, "a fresh launch starts with an empty queue (S07-A12)")
        app.buttons["progress.button"].tap()
        XCTAssertTrue(element(app, "progress.screen").waitForExistence(timeout: 10))
        XCTAssertEqual(element(app, "progress.reviewed").label, "1", "the skipped photo stays reviewed")
        XCTAssertEqual(element(app, "progress.queued").label, "0")
    }
}
