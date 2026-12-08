import XCTest

@testable import SwipeSwipe

/// Unit cases for S06 r1 (release verification): localization, accessibility policy, privacy manifest,
/// cache bounds and cancellation under rapid scrubbing. Synthetic identifiers only; no Photos access.
@MainActor
final class ReleaseUnitTests: XCTestCase {
    private let english = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_DE")
    private let utc = TimeZone(identifier: "UTC") ?? .current

    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    // MARK: S06-A02 localization

    // Unit-S06-A02: every count that names a noun picks its plural form from Localizable.stringsdict.
    func testUnitS06A02_countsArePluralAware() {
        let cases: [(String, Int, String)] = [
            ("progress.button", 1, "Progress: 1 photo left to review"),
            ("progress.button", 2, "Progress: 2 photos left to review"),
            ("progress.button", 0, "Progress: 0 photos left to review"),
            ("progress.unknownSizes", 1, "Size unknown for 1 photo."),
            ("progress.unknownSizes", 3, "Size unknown for 3 photos."),
            ("gallery.sizesPending", 1, "Reading the size of 1 more photo…"),
            ("gallery.sizesPending", 7, "Reading the sizes of 7 more photos…"),
            ("queue.deleted", 1, "1 photo deleted. Photos keeps it in Recently Deleted for a while."),
            ("queue.deleted", 2, "2 photos deleted. Photos keeps them in Recently Deleted for a while."),
            ("review.again.remaining", 1, "Review Again · 1 photo left"),
            ("review.again.remaining", 4, "Review Again · 4 photos left"),
        ]
        for (key, count, expected) in cases {
            XCTAssertEqual(L10n.format(key, count, locale: english), expected, key)
        }
        XCTAssertTrue(L10n.format("progress.unverified", 1, locale: english).hasPrefix("1 of them hasn't"))
        XCTAssertTrue(L10n.format("progress.unverified", 5, locale: english).hasPrefix("5 of them haven't"))
    }

    // Unit-S06-A02: counts without a noun use the locale's digits and grouping.
    func testUnitS06A02_numbersFollowTheLocale() {
        XCTAssertEqual(L10n.number(1234, locale: english), "1,234")
        XCTAssertEqual(L10n.number(1234, locale: german), "1.234")
        XCTAssertEqual(
            L10n.format("viewer.position", L10n.number(1234, locale: english), L10n.number(10_000, locale: english)),
            "1,234 of 10,000")
        XCTAssertEqual(
            L10n.format("progress.scope.showing", L10n.number(12), L10n.number(240)), "Photos shown: 12 of 240")
        XCTAssertEqual(L10n.format("queue.badge", L10n.number(2_500, locale: english)), "Queued for deletion: 2,500")
    }

    // Unit-S06-A02: the only metadata shown, the date, is localized; unknown dates show nothing.
    func testUnitS06A02_datesFollowTheLocale() {
        let date = Date(timeIntervalSince1970: 1_709_640_000) // 2024-03-05 12:00 UTC
        XCTAssertEqual(ViewerDate.text(for: date, locale: english, timeZone: utc), "March 5, 2024")
        XCTAssertEqual(ViewerDate.text(for: date, locale: german, timeZone: utc), "5. März 2024")
        XCTAssertNil(ViewerDate.text(for: nil, locale: english, timeZone: utc))
    }

    // Unit-S06-A03: formatters are reused and the cache stays bounded however often the locale changes.
    func testUnitS06A03_formatterCacheIsBounded() {
        let date = Date(timeIntervalSince1970: 0)
        for identifier in Locale.availableIdentifiers.prefix(40) {
            let locale = Locale(identifier: identifier)
            _ = ViewerDate.text(for: date, locale: locale, timeZone: utc)
            _ = L10n.number(42, locale: locale)
        }
        XCTAssertLessThanOrEqual(FormatterCache.shared.count, 2 * FormatterCache.limit)
    }

    // Unit-S06-A02: every key the app formats resolves to text, in the plain table or the plural table.
    func testUnitS06A02_everyFormattedKeyResolves() {
        let keys = [
            "progress.button", "progress.unverified", "progress.unknownSizes", "gallery.sizesPending", "queue.deleted",
            "review.again.remaining", "viewer.position", "viewer.zoom", "queue.badge", "queue.deleteSelected",
            "progress.scope.showing", "progress.estimate.value", "viewer.image",
        ]
        for key in keys {
            let text = L10n.string(key)
            XCTAssertFalse(text.isEmpty, key)
            XCTAssertNotEqual(text, key, "\(key) is missing")
        }
    }

    // MARK: S06-A02 accessibility policy

    // Unit-S06-A02: Reduce Motion turns the double-tap zoom into a jump.
    func testUnitS06A02_reduceMotionStopsZoomAnimation() {
        XCTAssertTrue(ZoomPolicy.animatesZoom(reduceMotion: false))
        XCTAssertFalse(ZoomPolicy.animatesZoom(reduceMotion: true))
    }

    // Unit-S06-A02 / S07-A03: the action row is icon-only at every text size, with targets of at least
    // 44 × 44 pt; names stay for VoiceOver and the Large Content Viewer (checked by UI-S06-A02).
    func testUnitS07A03_actionRowIsIconOnlyWithLargeTargets() {
        XCTAssertGreaterThanOrEqual(ActionBar.side, 44)
    }

    // MARK: S06-A01 privacy

    // Unit-S06-A01: the bundled privacy manifest declares no tracking, no collected data and one
    // required-reason API (system uptime for throttling, reason 35F9.1).
    func testUnitS06A01_privacyManifestDeclaresNoTrackingOrCollection() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let data = try Data(contentsOf: url)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((plist["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        XCTAssertEqual((plist["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0)
        let apis = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        XCTAssertEqual(apis.count, 1)
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPIType"] as? String, "NSPrivacyAccessedAPICategorySystemBootTime")
        XCTAssertEqual(apis.first?["NSPrivacyAccessedAPITypeReasons"] as? [String], ["35F9.1"])
    }

    // MARK: S06-A03 cache bounds and cancellation

    // Unit-S06-A03: fling through 10,000 synthetic cells. Requests stay within the limit, every cell that
    // leaves is cancelled, and the decoded cache never exceeds its cost bound.
    func testUnitS06A03_rapidGridScrollingStaysBounded() {
        let limits = GalleryStore.Limits(maxActiveRequests: 12, cacheCostLimit: 64 * 1024, maxPreheatExtra: 120)
        let fixture = GalleryFixture(status: .authorized, limits: limits)
        let ids = fixture.startBrowsing(count: 10_000)
        let window = 30
        var peakActive = 0
        var peakCost = 0
        for start in stride(from: 0, to: ids.count - window, by: window) {
            let visible = Array(ids[start..<(start + window)])
            fixture.show(visible, from: start)
            peakActive = max(peakActive, fixture.store.activeRequestCount)
            for id in visible.prefix(4) where fixture.loader.token(for: id) != nil {
                fixture.deliver(id, .image(GalleryFixture.image(side: 40), degraded: false))
            }
            peakCost = max(peakCost, fixture.store.cachedImageCost)
            for id in visible { fixture.store.thumbnailDisappeared(id) }
        }
        XCTAssertLessThanOrEqual(peakActive, limits.maxActiveRequests)
        XCTAssertLessThanOrEqual(peakCost, limits.cacheCostLimit)
        XCTAssertEqual(fixture.store.activeRequestCount, 0, "no request outlives its cell")
        let issued = Set(fixture.loader.requests.map(\.token))
        let finished = Set(fixture.loader.cancelled)
        XCTAssertLessThanOrEqual(issued.count, ids.count, "no cell is requested twice in one pass")
        XCTAssertFalse(finished.isEmpty, "cells that scroll away are cancelled")
    }

    // Unit-S06-A03: scrub across 10,000 photos for ten simulated seconds with 1,000 moves. At most one
    // viewer request is live, every superseded one is cancelled, the rate stays at ten per second plus
    // the trailing one, and the end selects and loads the photo under the finger.
    func testUnitS06A03_rapidScrubbingCancelsEverySupersededRequest() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(10_000))
        fixture.start()
        fixture.viewer.open(id(0))
        let before = fixture.loader.viewerRequests.count
        let cancelledBefore = fixture.loader.cancelled.count
        fixture.viewer.beginScrub()
        for step in 1...1_000 {
            fixture.viewer.moveScrub(itemOffset: Double(step * 7 % 9_000))
            fixture.clock.advance(by: 0.01)
        }
        fixture.clock.advance(by: 0.2)
        let previews = fixture.loader.viewerRequests.count - before
        XCTAssertLessThanOrEqual(previews, 102, "ten per second for ten seconds, plus the first and trailing")
        XCTAssertGreaterThan(previews, 50, "previews keep following the finger")
        XCTAssertEqual(
            fixture.loader.cancelled.count - cancelledBefore, previews, "each preview replaced the one before it")
        let target = fixture.viewer.shownID
        fixture.viewer.endScrub()
        XCTAssertEqual(fixture.viewer.selectedID, target)
        XCTAssertEqual(fixture.viewer.activeViewerRequestID, target, "one live request, for the selection")
    }

    // Perf-S06-A03: the arrangement, grouped numbers and date labels for a 10,000-cell pass (synthetic).
    func testPerfS06A03_labelling10kCells() {
        let entries = ViewerFixture.dated(10_000)
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            var total = 0
            for (index, entry) in entries.enumerated() {
                total += (ViewerDate.text(for: entry.date, locale: english, timeZone: utc) ?? "").count
                total += L10n.number(index, locale: english).count
            }
            XCTAssertGreaterThan(total, 0)
        }
    }
}
