import XCTest

@testable import SwipeSwipe

/// Unit cases for S02 r1: viewer, filmstrip, sort and resume. Synthetic identifiers only; no Photos.
@MainActor
final class ViewerUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    // MARK: S02-A01 zoom, date, single viewer request

    func testUnitS02A01_zoomTogglesFitAndTwoXAndClampsOneToFour() {
        XCTAssertEqual(ZoomPolicy.doubleTapTarget(from: 1), 2)
        XCTAssertEqual(ZoomPolicy.doubleTapTarget(from: 2), 1)
        XCTAssertEqual(ZoomPolicy.doubleTapTarget(from: 3.5), 1, "any zoomed scale returns to fit")
        XCTAssertEqual(ZoomPolicy.clamp(0.4), 1)
        XCTAssertEqual(ZoomPolicy.clamp(2.5), 2.5)
        XCTAssertEqual(ZoomPolicy.clamp(9), 4)
        XCTAssertEqual(ZoomPolicy.clamp(.nan), 1)
        XCTAssertFalse(ZoomPolicy.isZoomed(1), "no pan at fit")
        XCTAssertTrue(ZoomPolicy.isZoomed(1.5), "pan while zoomed")
        let fitted = ZoomPolicy.fittedSize(image: CGSize(width: 900, height: 1200), in: CGSize(width: 390, height: 844))
        XCTAssertEqual(fitted.width, 390, accuracy: 0.001)
        XCTAssertEqual(fitted.height, 520, accuracy: 0.001)
        XCTAssertEqual(ZoomPolicy.fittedSize(image: .zero, in: CGSize(width: 390, height: 844)), .zero)
    }

    func testUnitS02A01_dateIsLocaleFormattedDateOnlyAndOmittedWhenUnknown() {
        let utc = TimeZone(identifier: "UTC") ?? .current
        let date = Date(timeIntervalSince1970: 1_796_040_000)  // 2026-11-30 12:00 UTC
        XCTAssertEqual(ViewerDate.text(for: date, locale: Locale(identifier: "en_US"), timeZone: utc), "November 30, 2026")
        XCTAssertEqual(ViewerDate.text(for: date, locale: Locale(identifier: "de_DE"), timeZone: utc), "30. November 2026")
        XCTAssertNil(ViewerDate.text(for: nil))

        var entries = ViewerFixture.dated(3)
        entries[1] = AssetEntry(id: id(1), date: nil)
        var fixture = ViewerFixture(entries: entries)
        fixture.start()
        fixture.viewer.open(id(0))
        XCTAssertNotNil(fixture.viewer.shownDateText)
        fixture.viewer.selectFromFilmstrip(id(1))
        XCTAssertNil(fixture.viewer.shownDateText, "unknown dates are omitted")
    }

    func testUnitS02A01_openingRequestsOneViewerImageAtViewerSize() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(10))
        fixture.start()
        fixture.viewer.configureViewer(pixelSize: PixelSize(width: 1170, height: 2532))
        fixture.viewer.open(id(4))
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertEqual(fixture.viewer.selectedID, id(4))
        XCTAssertEqual(fixture.loader.viewerRequests.map(\.id), [id(4)])
        XCTAssertEqual(fixture.loader.viewerRequests.first?.size, PixelSize(width: 1893, height: 4096), "2x, longest side capped")

        fixture.viewer.selectFromFilmstrip(id(5))
        XCTAssertEqual(fixture.loader.viewerRequests.map(\.id), [id(4), id(5)])
        XCTAssertEqual(fixture.loader.cancelled, [fixture.loader.viewerToken(for: id(4))].compactMap { $0 }, "one at a time")
        XCTAssertEqual(fixture.viewer.activeViewerRequestID, id(5))

        fixture.viewer.close()
        XCTAssertEqual(fixture.viewer.route, .grid)
        XCTAssertNil(fixture.viewer.activeViewerRequestID, "exit cancels viewer work")
        XCTAssertEqual(fixture.store.scrollTarget?.id, id(5), "the grid returns to the active photo")
    }

    // MARK: S02-A02 filmstrip press, drag, end and cancel

    func testUnitS02A02_dragHighlightsAndEndSelectsWithoutMutatingPhotos() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(20))
        fixture.start()
        fixture.viewer.open(id(5))
        fixture.viewer.beginScrub()
        fixture.viewer.moveScrub(itemOffset: 1.2)
        XCTAssertEqual(fixture.viewer.shownID, id(6))
        fixture.viewer.moveScrub(itemOffset: 3)
        XCTAssertEqual(fixture.viewer.shownID, id(8), "preview follows the highlighted item")
        XCTAssertEqual(fixture.viewer.selectedID, id(5), "the selection waits for the end")
        fixture.viewer.moveScrub(itemOffset: -40)
        XCTAssertEqual(fixture.viewer.shownID, id(0), "clamped at the first item")
        fixture.viewer.moveScrub(itemOffset: 3)
        fixture.viewer.endScrub()
        XCTAssertNil(fixture.viewer.scrub)
        XCTAssertEqual(fixture.viewer.selectedID, id(8))
        XCTAssertEqual(fixture.viewer.shownID, id(8))

        fixture.clock.advance(by: 0.3)
        XCTAssertEqual(fixture.state.resumeWrites, [id(8)], "only the committed selection is persisted")
        XCTAssertEqual(fixture.gallery.system.settingsOpened, 0)
        XCTAssertEqual(fixture.gallery.system.pickerPresented, 0)
        XCTAssertEqual(fixture.gallery.authorizer.requestCount, 0, "no gesture reaches Photos beyond reads")
    }

    func testUnitS02A02_cancellationRestoresInitialSelection() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(20))
        fixture.start()
        fixture.viewer.open(id(5))
        fixture.clock.advance(by: 0.3)
        fixture.viewer.beginScrub()
        fixture.viewer.moveScrub(itemOffset: 4)
        XCTAssertEqual(fixture.viewer.shownID, id(9))
        fixture.viewer.cancelScrub()
        XCTAssertNil(fixture.viewer.scrub)
        XCTAssertEqual(fixture.viewer.selectedID, id(5))
        XCTAssertEqual(fixture.viewer.shownID, id(5))
        XCTAssertEqual(fixture.viewer.activeViewerRequestID, id(5), "the initial photo is loaded again")
        fixture.clock.advance(by: 1)
        XCTAssertEqual(fixture.state.resumeWrites, [id(5)], "a cancelled press writes nothing")

        fixture.viewer.beginScrub()
        fixture.viewer.moveScrub(itemOffset: 2)
        fixture.viewer.didEnterBackground()
        XCTAssertNil(fixture.viewer.scrub, "backgrounding cancels the press")
        XCTAssertEqual(fixture.viewer.selectedID, id(5))
    }

    func testUnitS02A02_scrubPreviewsAreThrottledToTenPerSecond() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(40))
        fixture.start()
        fixture.viewer.open(id(0))
        let before = fixture.loader.viewerRequests.count
        fixture.viewer.beginScrub()
        for step in 1...15 {
            fixture.viewer.moveScrub(itemOffset: Double(step))
        }
        XCTAssertEqual(fixture.loader.viewerRequests.count - before, 1, "one immediate preview")
        fixture.clock.advance(by: 0.1)
        XCTAssertEqual(fixture.loader.viewerRequests.count - before, 2, "one trailing preview")
        XCTAssertEqual(fixture.loader.viewerRequests.last?.id, id(15))
        fixture.viewer.endScrub()
        XCTAssertEqual(fixture.viewer.selectedID, id(15))
        XCTAssertEqual(fixture.viewer.activeViewerRequestID, id(15), "the final selection is not throttled")
    }

    func testUnitS02A02_previewFollowsStableIdentityAcrossChanges() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(20))
        fixture.start()
        fixture.viewer.open(id(5))
        fixture.viewer.beginScrub()
        fixture.viewer.moveScrub(itemOffset: 2)
        XCTAssertEqual(fixture.viewer.shownID, id(7))

        // Two newer photos arrive: every index shifts by two.
        let newer = [
            AssetEntry(id: AssetID(rawValue: "new-a"), date: Date(timeIntervalSince1970: 1_800_000_000)),
            AssetEntry(id: AssetID(rawValue: "new-b"), date: Date(timeIntervalSince1970: 1_800_000_100)),
        ]
        fixture.replaceEntries(newer + fixture.entries, invalidated: [])
        XCTAssertEqual(fixture.viewer.shownID, id(7), "the highlight keeps its identity")
        XCTAssertEqual(fixture.viewer.shownIndex, 9)
        fixture.viewer.moveScrub(itemOffset: 3)
        XCTAssertEqual(fixture.viewer.shownID, id(8), "movement continues from the same photo")
        fixture.viewer.endScrub()
        XCTAssertEqual(fixture.viewer.selectedID, id(8))
    }

    // MARK: S02-A03 sort

    func testUnitS02A03_datesOrderBothWaysNilLastIdentifierTies() {
        let day = Date(timeIntervalSince1970: 1_796_040_000)
        let entries = [
            AssetEntry(id: AssetID(rawValue: "c"), date: day),
            AssetEntry(id: AssetID(rawValue: "z"), date: nil),
            AssetEntry(id: AssetID(rawValue: "a"), date: day),
            AssetEntry(id: AssetID(rawValue: "old"), date: day.addingTimeInterval(-86_400)),
            AssetEntry(id: AssetID(rawValue: "new"), date: day.addingTimeInterval(86_400)),
            AssetEntry(id: AssetID(rawValue: "m"), date: nil),
        ]
        XCTAssertEqual(
            AssetOrdering.sorted(entries, by: .newestFirst).map(\.id.rawValue), ["new", "a", "c", "old", "m", "z"])
        XCTAssertEqual(
            AssetOrdering.sorted(entries, by: .oldestFirst).map(\.id.rawValue), ["old", "a", "c", "new", "m", "z"])
        let list = OrderedAssetList(AssetOrdering.sorted(entries, by: .newestFirst))
        XCTAssertEqual(list.index(of: AssetID(rawValue: "old")), 3)
        XCTAssertNil(list.date(at: 4))
        XCTAssertNil(list.index(of: AssetID(rawValue: "missing")))
        XCTAssertEqual(DisplayOrder(stored: nil), .newestFirst)
        XCTAssertEqual(DisplayOrder(stored: "largest"), .newestFirst, "unknown values fall back to newest first")
    }

    func testUnitS02A03_sortChangePreservesActiveIDAnchorAndThumbnails() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(30))
        fixture.start()
        let visible = (0..<12).map { id($0) }
        fixture.gallery.show(visible)
        for item in visible { fixture.gallery.deliver(item, .image(GalleryFixture.image(), degraded: false)) }
        let cached = fixture.store.cachedImageCount
        fixture.viewer.open(id(3))
        fixture.viewer.close()

        let serial = fixture.store.scrollTarget?.serial ?? 0
        fixture.store.setSort(.oldestFirst, anchor: fixture.viewer.selectedID)
        XCTAssertEqual(fixture.gallery.source.orders, [.newestFirst, .oldestFirst])
        XCTAssertEqual(fixture.state.sortWrites, [.oldestFirst])
        fixture.publish(invalidated: [], order: .oldestFirst)
        XCTAssertEqual(fixture.store.assets.id(at: 0), id(29))
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "the active photo is kept")
        XCTAssertEqual(fixture.store.scrollTarget?.id, id(3), "the grid anchors on the active photo")
        XCTAssertGreaterThan(fixture.store.scrollTarget?.serial ?? 0, serial, "a new scroll request after the reorder")
        XCTAssertEqual(fixture.store.cachedImageCount, cached, "a reorder keeps thumbnails")

        // Without an active photo the first visible grid item is the anchor.
        var plain = ViewerFixture(entries: ViewerFixture.dated(30))
        plain.start()
        plain.gallery.show((6..<18).map { id($0) }, from: 6)
        plain.store.setSort(.oldestFirst)
        plain.publish(invalidated: [], order: .oldestFirst)
        XCTAssertEqual(plain.store.scrollTarget?.id, id(6))
    }

    func testUnitS02A03_savedSortIsUsedAtLaunch() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(5), saved: LocalState(sort: .oldestFirst))
        fixture.start()
        XCTAssertEqual(fixture.gallery.source.orders, [.oldestFirst])
        XCTAssertEqual(fixture.store.assets.id(at: 0), id(4))
        XCTAssertEqual(ViewerFixture(entries: []).store.sort, .newestFirst, "fresh state is newest first")
    }

    // MARK: S02-A04 resume and late callbacks

    func testUnitS02A04_resumeOpensViewerOnlyWhenAccessibleAndInScope() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(10), saved: LocalState(resumeID: id(6)))
        fixture.start()
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertEqual(fixture.viewer.selectedID, id(6))
        XCTAssertEqual(fixture.loader.viewerRequests.map(\.id), [id(6)])

        var outOfScope = ViewerFixture(
            status: .limited, entries: ViewerFixture.dated(3), saved: LocalState(resumeID: id(6)))
        outOfScope.start()
        XCTAssertEqual(outOfScope.viewer.route, .grid, "not in the authorized scope")
        XCTAssertTrue(outOfScope.loader.viewerRequests.isEmpty)

        let denied = ViewerFixture(status: .denied, entries: ViewerFixture.dated(10), saved: LocalState(resumeID: id(6)))
        denied.store.start()
        XCTAssertEqual(denied.viewer.route, .grid)
        XCTAssertEqual(denied.store.screen, .denied)
        XCTAssertTrue(denied.loader.viewerRequests.isEmpty)
    }

    func testUnitS02A04_lateCallbacksCannotReplaceSelectedImage() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(10))
        fixture.start()
        fixture.viewer.open(id(1))
        let staleToken = fixture.loader.viewerToken(for: id(1))
        fixture.viewer.selectFromFilmstrip(id(2))
        if let staleToken {
            fixture.viewer.receiveViewer(staleToken, .image(GalleryFixture.image(), degraded: false))
        }
        XCTAssertNil(fixture.viewer.viewerImage, "a late callback for the previous photo is ignored")

        fixture.deliverViewer(id(2), .image(GalleryFixture.image(side: 4), degraded: true))
        XCTAssertEqual(fixture.viewer.viewerImage?.id, id(2))
        XCTAssertEqual(fixture.viewer.viewerPhase, .preview)
        fixture.deliverViewer(id(2), .image(GalleryFixture.image(side: 8), degraded: false))
        XCTAssertEqual(fixture.viewer.viewerPhase, .localFinal)
        fixture.deliverViewer(id(2), .unavailable)
        XCTAssertEqual(fixture.viewer.viewerPhase, .localFinal, "duplicate callbacks after the final are ignored")
        XCTAssertEqual(fixture.viewer.viewerImage?.image.size.width, 8)
    }

    func testUnitS02A04_resumeWritesAreDebouncedAndFlushedOnBackground() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(10))
        fixture.start()
        fixture.viewer.open(id(1))
        fixture.viewer.selectFromFilmstrip(id(2))
        fixture.viewer.selectFromFilmstrip(id(3))
        XCTAssertTrue(fixture.state.resumeWrites.isEmpty, "debounced")
        fixture.viewer.didEnterBackground()
        XCTAssertEqual(fixture.state.resumeWrites, [id(3)])
        XCTAssertEqual(fixture.state.flushes, 1)
        XCTAssertNil(fixture.viewer.viewerImage, "background drops the decoded viewer image")
        fixture.clock.advance(by: 1)
        XCTAssertEqual(fixture.state.resumeWrites, [id(3)], "no duplicate write after the flush")
    }

    func testUnitS02A04_removedSelectionMovesToAdjacentSurvivorThenGrid() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(6))
        fixture.start()
        fixture.viewer.open(id(3))
        fixture.replaceEntries(fixture.entries.filter { $0.id != id(3) }, invalidated: [id(3)])
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "previous item in the former order first")

        fixture.replaceEntries(fixture.entries.filter { $0.id != id(2) && $0.id != id(1) && $0.id != id(0) }, invalidated: nil)
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "opposite direction when nothing earlier survives")
        XCTAssertEqual(fixture.viewer.route, .viewer)

        fixture.replaceEntries([], invalidated: nil)
        XCTAssertEqual(fixture.viewer.route, .grid, "nothing survives: back to the grid")
        XCTAssertNil(fixture.viewer.selectedID)
    }

    func testUnitS02A04_editedSelectedPhotoReloadsCurrentVersion() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(6))
        fixture.start()
        fixture.viewer.open(id(2))
        fixture.deliverViewer(id(2), .image(GalleryFixture.image(), degraded: false))
        let before = fixture.loader.viewerRequests.count
        fixture.publish(invalidated: [id(2)])
        XCTAssertEqual(fixture.loader.viewerRequests.count, before + 1)
        XCTAssertEqual(fixture.loader.viewerRequests.last?.id, id(2))
        fixture.publish(invalidated: [id(4)])
        XCTAssertEqual(fixture.loader.viewerRequests.count, before + 1, "unrelated edits keep the image")
    }
}
