import XCTest

@testable import SwipeSwipe

/// Local unit cases for S01 r1. Synthetic doubles only: no Photos, no UI automation, no store.
@MainActor
final class GalleryUnitTests: XCTestCase {
    private var appInfo: [String: Any] { Bundle.main.infoDictionary ?? [:] }

    // MARK: Unit-S01-A01 · explain once, request readWrite, full or limited

    func testUnitS01A01_undeterminedExplainsWithoutPrompting() {
        let fixture = GalleryFixture(status: .notDetermined)
        fixture.store.start()
        XCTAssertEqual(fixture.store.screen, .explain)
        XCTAssertEqual(fixture.authorizer.requestCount, 0, "no system prompt before Continue")
        XCTAssertEqual(fixture.source.activations, 0, "no library access before authorization")
    }

    func testUnitS01A01_continueWithFullAccessOpensGallery() async {
        let fixture = GalleryFixture(status: .notDetermined, grant: .authorized)
        fixture.store.start()
        await fixture.store.requestAccess()
        XCTAssertEqual(fixture.authorizer.requestCount, 1)
        XCTAssertEqual(fixture.store.screen, .gallery(limited: false))
        XCTAssertFalse(fixture.store.isLimited)
        XCTAssertEqual(fixture.source.activations, 1)
        fixture.store.manageSelection()
        XCTAssertEqual(fixture.system.pickerPresented, 0, "Manage Selection is for limited access only")
    }

    func testUnitS01A01_continueWithLimitedAccessOffersManageSelection() async {
        let fixture = GalleryFixture(status: .notDetermined, grant: .limited)
        fixture.store.start()
        await fixture.store.requestAccess()
        XCTAssertEqual(fixture.store.screen, .gallery(limited: true))
        XCTAssertTrue(fixture.store.isLimited)
        fixture.store.manageSelection()
        XCTAssertEqual(fixture.system.pickerPresented, 1)
    }

    func testUnitS01A01_repeatedContinueRequestsOnlyOnce() async {
        let fixture = GalleryFixture(status: .notDetermined, grant: .denied)
        let store = fixture.store
        store.start()
        let first = Task { await store.requestAccess() }
        let second = Task { await store.requestAccess() }
        await first.value
        await second.value
        await store.requestAccess()
        XCTAssertEqual(fixture.authorizer.requestCount, 1, "explain and request once")
        XCTAssertEqual(fixture.store.screen, .denied)
    }

    func testUnitS01A01_infoPlistDeclaresReadWriteUsageAndSuppressesAutomaticLimitedAlert() throws {
        let usage = try XCTUnwrap(appInfo["NSPhotoLibraryUsageDescription"] as? String)
        XCTAssertFalse(usage.isEmpty)
        let localized = Bundle.main.localizedString(
            forKey: "NSPhotoLibraryUsageDescription", value: nil, table: "InfoPlist")
        XCTAssertNotEqual(localized, "NSPhotoLibraryUsageDescription", "usage description is localized")
        XCTAssertEqual(appInfo["PHPhotoLibraryPreventAutomaticLimitedAccessAlert"] as? Bool, true)
        for key in ["access.explain", "access.continue", "gallery.manageSelection"] {
            XCTAssertNotEqual(L10n.string(key), key, "unresolved key \(key)")
        }
    }

    // MARK: Unit-S01-A02 · denied, restricted, unknown; foreground refetch; never reprompt

    func testUnitS01A02_deniedOffersSettingsAndNeverPrompts() async {
        let fixture = GalleryFixture(status: .denied)
        fixture.store.start()
        XCTAssertEqual(fixture.store.screen, .denied)
        await fixture.store.requestAccess()
        fixture.store.didBecomeActive()
        XCTAssertEqual(fixture.authorizer.requestCount, 0, "never repeatedly prompt")
        fixture.store.openSettings()
        XCTAssertEqual(fixture.system.settingsOpened, 1)
    }

    func testUnitS01A02_restrictedExplainsWithoutSettings() {
        let fixture = GalleryFixture(status: .restricted)
        fixture.store.start()
        XCTAssertEqual(fixture.store.screen, .restricted)
        fixture.store.openSettings()
        XCTAssertEqual(fixture.system.settingsOpened, 0)
        XCTAssertEqual(fixture.source.activations, 0)
    }

    func testUnitS01A02_unrecognizedStatusIsUnsupported() {
        let fixture = GalleryFixture(status: .unknown(rawValue: 42))
        fixture.store.start()
        XCTAssertEqual(fixture.store.screen, .unsupported)
        XCTAssertEqual(fixture.source.activations, 0)
    }

    func testUnitS01A02_foregroundRefetchesAuthorization() {
        let fixture = GalleryFixture(status: .denied)
        fixture.store.start()
        fixture.authorizer.status = .limited
        fixture.store.didBecomeActive()
        XCTAssertEqual(fixture.store.screen, .gallery(limited: true))
        XCTAssertEqual(fixture.source.activations, 1)
        fixture.authorizer.status = .restricted
        fixture.store.didBecomeActive()
        XCTAssertEqual(fixture.store.screen, .restricted)
        XCTAssertEqual(fixture.source.deactivations, 1)
        XCTAssertEqual(fixture.authorizer.requestCount, 0)
    }

    // MARK: Unit-S01-A03 · lazy, bounded image requests

    func testUnitS01A03_largeListIsNotMaterialized() {
        let fixture = GalleryFixture(status: .authorized)
        fixture.store.start()
        let list = CountingAssetList(count: 10_000)
        fixture.store.apply(LibrarySnapshot(generation: 1, assets: list, invalidated: []))
        XCTAssertEqual(fixture.store.content, .items)
        XCTAssertEqual(list.lookupCount, 0, "no identifiers resolved before cells appear")
        XCTAssertEqual(fixture.loader.requests.count, 0, "unknown stays unknown until requested")
        fixture.show((0..<24).map(GalleryFixture.id))
        XCTAssertLessThanOrEqual(list.lookupCount, 24 + 24, "only the visible rows plus one viewport of preheat")
    }

    func testUnitS01A03_atMostTwelveActiveRequestsWithGridPixelSize() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 40)
        let size = PixelSize(width: 291, height: 291)
        fixture.store.configureGrid(cellPixelSize: size)
        fixture.show(Array(ids.prefix(20)))
        XCTAssertEqual(fixture.loader.requests.count, 12)
        XCTAssertEqual(fixture.store.activeRequestCount, 12)
        XCTAssertTrue(fixture.loader.requests.allSatisfy { $0.size == size })
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        XCTAssertEqual(fixture.loader.requests.count, 13, "a finished request admits the next")
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .localFinal)
    }

    func testUnitS01A03_disappearingCellCancelsAndDequeues() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 20)
        fixture.show(Array(ids.prefix(14)))
        fixture.store.thumbnailDisappeared(ids[0])
        fixture.store.thumbnailDisappeared(ids[13])
        let firstToken = fixture.loader.requests[0].token
        XCTAssertEqual(fixture.loader.cancelled, [firstToken])
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .unknown)
        XCTAssertEqual(fixture.loader.requestCount(for: ids[13]), 0, "queued item dequeued, never requested")
        XCTAssertEqual(fixture.loader.requestCount(for: ids[12]), 1)
        fixture.store.receive(firstToken, .image(GalleryFixture.image(), degraded: false))
        XCTAssertNil(fixture.store.image(for: ids[0]), "late callback for a cancelled request is ignored")
    }

    func testUnitS01A03_degradedThenFinalThenDuplicateCallbacks() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 3)
        fixture.show([ids[0]])
        let token = try? XCTUnwrap(fixture.loader.token(for: ids[0]))
        fixture.deliver(ids[0], .image(GalleryFixture.image(side: 4), degraded: true))
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .preview)
        XCTAssertEqual(fixture.store.activeRequestCount, 1, "waits for the final image")
        fixture.deliver(ids[0], .image(GalleryFixture.image(side: 8), degraded: false))
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .localFinal)
        XCTAssertEqual(fixture.store.activeRequestCount, 0)
        if let token { fixture.store.receive(token, .failed) }
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .localFinal, "duplicate callback ignored")
        fixture.store.receive(RequestToken(rawValue: 9_999), .unavailable)
        XCTAssertTrue(fixture.store.unavailableIDs.isEmpty, "unknown token ignored")
    }

    func testUnitS01A03_preheatIsBoundedExcludesVisibleAndUsesRequestSize() {
        let fixture = GalleryFixture(status: .authorized)
        fixture.store.start()
        let list = CountingAssetList(count: 10_000)
        fixture.store.apply(LibrarySnapshot(generation: 1, assets: list, invalidated: []))
        let visible = (100..<200).map(GalleryFixture.id)
        fixture.show(visible, from: 100)
        let window = Set((40..<260).map(GalleryFixture.id))
        XCTAssertLessThanOrEqual(fixture.store.preheatedIDs.count, 120, "bounded while scrolling")
        XCTAssertTrue(fixture.store.preheatedIDs.isSubset(of: window), "never outside one viewport each side")

        // Between quarter-viewport steps a newly visible item may stay preheated; every window
        // recomputation drops visible items and fills the window exactly.
        fixture.store.apply(LibrarySnapshot(generation: 2, assets: list, invalidated: []))
        XCTAssertTrue(fixture.store.preheatedIDs.isDisjoint(with: visible))
        XCTAssertEqual(fixture.store.preheatedIDs, window.subtracting(visible))
        XCTAssertEqual(fixture.loader.preheatSizes, [fixture.store.thumbnailSize])
        XCTAssertEqual(PreheatWindow.range(visible: 100...199, count: 10_000, maxExtra: 120), 40..<260)
        XCTAssertEqual(PreheatWindow.range(visible: 0...9, count: 15, maxExtra: 120), 0..<15)
        XCTAssertEqual(PreheatWindow.range(visible: 0...0, count: 0, maxExtra: 120), 0..<0)
    }

    func testUnitS01A03_thumbnailCacheIsCostBounded() {
        let imageCost = GalleryFixture.image(side: 10).byteCost
        var limits = GalleryStore.Limits()
        limits.cacheCostLimit = imageCost * 3
        let fixture = GalleryFixture(status: .authorized, limits: limits)
        let ids = fixture.startBrowsing(count: 6)
        fixture.show(Array(ids.prefix(6)))
        for id in ids.prefix(5) {
            fixture.deliver(id, .image(GalleryFixture.image(side: 10), degraded: false))
        }
        XCTAssertEqual(fixture.store.cachedImageCount, 3)
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .unknown, "evicted rendition becomes unknown again")
        XCTAssertNotNil(fixture.store.image(for: ids[4]))

        var cache = ThumbnailCache(costLimit: imageCost * 2)
        cache.insert(GalleryFixture.image(side: 10), for: ids[0])
        cache.insert(GalleryFixture.image(side: 10), for: ids[1])
        _ = cache.image(for: ids[0])
        XCTAssertEqual(cache.insert(GalleryFixture.image(side: 10), for: ids[2]), [ids[1]], "least recently used goes first")
        XCTAssertEqual(cache.insert(GalleryFixture.image(side: 100), for: ids[3]), [ids[3]], "oversized image not kept")
        XCTAssertLessThanOrEqual(cache.totalCost, cache.costLimit)
    }

    // MARK: Unit-S01-A04 · unavailable or failed renditions, retry, filter

    func testUnitS01A04_unknownUntilRequested() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 5)
        XCTAssertTrue(ids.allSatisfy { fixture.store.phase(for: $0) == .unknown })
        XCTAssertTrue(fixture.store.unavailableIDs.isEmpty)
    }

    func testUnitS01A04_cloudOnlyMarksOnlyThatRenditionAndRetries() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 3)
        fixture.show(ids)
        fixture.deliver(ids[1], .unavailable)
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        XCTAssertEqual(fixture.store.phase(for: ids[1]), .unavailable)
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .localFinal)
        XCTAssertEqual(fixture.store.phase(for: ids[2]), .requesting)
        XCTAssertEqual(fixture.store.unavailableIDs, [ids[1]])

        fixture.store.retry(ids[1])
        XCTAssertEqual(fixture.loader.requestCount(for: ids[1]), 2)
        XCTAssertEqual(fixture.store.unavailableIDs, [ids[1]], "stays in the filter until it loads")
        fixture.deliver(ids[1], .image(GalleryFixture.image(), degraded: false))
        XCTAssertEqual(fixture.store.phase(for: ids[1]), .localFinal)
        XCTAssertTrue(fixture.store.unavailableIDs.isEmpty)
    }

    func testUnitS01A04_failureIsDistinctAndRetryable() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 2)
        fixture.show(ids)
        fixture.deliver(ids[0], .failed)
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .failed)
        XCTAssertEqual(fixture.store.unavailableIDs, [ids[0]])
        fixture.store.retry(ids[1])
        XCTAssertEqual(fixture.loader.requestCount(for: ids[1]), 1, "retry only applies to unavailable or failed")
        fixture.store.retry(ids[0])
        fixture.deliver(ids[0], .unavailable)
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .unavailable)
        XCTAssertEqual(fixture.store.unavailableIDs, [ids[0]], "listed once")
    }

    func testUnitS01A04_localPreviewSurvivesUnavailableFinal() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 1)
        fixture.show(ids)
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: true))
        fixture.deliver(ids[0], .unavailable)
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .preview)
        XCTAssertNotNil(fixture.store.image(for: ids[0]))
        XCTAssertTrue(fixture.store.unavailableIDs.isEmpty)
    }

    // MARK: Unit-S01-A05 · empty vs unavailable, scope shrink, revocation

    func testUnitS01A05_emptyIsDistinctFromAllUnavailable() {
        let empty = GalleryFixture(status: .limited)
        empty.startBrowsing(count: 0)
        XCTAssertEqual(empty.store.content, .empty)
        XCTAssertTrue(empty.store.isLimited, "Manage Selection stays available when nothing is selected")

        let cloud = GalleryFixture(status: .authorized)
        let ids = cloud.startBrowsing(count: 2)
        XCTAssertEqual(cloud.store.content, .items)
        cloud.show(ids)
        cloud.deliver(ids[0], .unavailable)
        XCTAssertEqual(cloud.store.content, .items)
        cloud.deliver(ids[1], .unavailable)
        XCTAssertEqual(cloud.store.content, .allUnavailable)
    }

    func testUnitS01A05_scopeShrinkPurgesOnlyRevokedImages() {
        let fixture = GalleryFixture(status: .limited)
        let ids = fixture.startBrowsing(count: 4)
        fixture.show(ids)
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        fixture.deliver(ids[1], .image(GalleryFixture.image(), degraded: false))
        fixture.deliver(ids[2], .unavailable)
        let pendingToken = fixture.loader.token(for: ids[3])

        let kept = [ids[0]]
        fixture.store.apply(
            LibrarySnapshot(generation: 2, assets: StaticAssetList(ids: kept), invalidated: Set(ids.dropFirst())))
        XCTAssertNotNil(fixture.store.image(for: ids[0]))
        XCTAssertNil(fixture.store.image(for: ids[1]), "revoked thumbnail purged from memory")
        XCTAssertEqual(fixture.store.phase(for: ids[1]), .unknown)
        XCTAssertEqual(fixture.loader.requestCount(for: ids[1]), 1, "revoked cell is not requested again")
        XCTAssertTrue(fixture.store.unavailableIDs.isEmpty)
        XCTAssertTrue(fixture.loader.cancelled.contains { $0 == pendingToken })
        XCTAssertEqual(fixture.store.assets.count, 1)
        XCTAssertTrue(fixture.store.isLimited)
    }

    func testUnitS01A05_editedVisiblePhotoReloadsCurrentVersion() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 3)
        fixture.show(ids)
        fixture.deliver(ids[1], .image(GalleryFixture.image(), degraded: false))
        fixture.store.apply(LibrarySnapshot(generation: 2, assets: StaticAssetList(ids: ids), invalidated: [ids[1]]))
        XCTAssertNil(fixture.store.image(for: ids[1]), "stale edit purged")
        XCTAssertEqual(fixture.loader.requestCount(for: ids[1]), 2, "still visible, so the current version is requested")
        XCTAssertEqual(fixture.loader.requestCount(for: ids[0]), 1, "untouched cells are not reloaded")
    }

    func testUnitS01A05_nonIncrementalOrMissedChangePurgesAll() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 3)
        fixture.show([ids[0]])
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        fixture.store.apply(LibrarySnapshot(generation: 2, assets: StaticAssetList(ids: ids), invalidated: nil))
        XCTAssertNil(fixture.store.image(for: ids[0]))
        XCTAssertEqual(fixture.loader.requestCount(for: ids[0]), 2, "visible cell requested again")

        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        fixture.store.apply(LibrarySnapshot(generation: 4, assets: StaticAssetList(ids: ids), invalidated: []))
        XCTAssertNil(fixture.store.image(for: ids[0]), "a generation gap is treated as unknown change")

        fixture.store.apply(LibrarySnapshot(generation: 3, assets: StaticAssetList(ids: []), invalidated: []))
        XCTAssertEqual(fixture.store.assets.count, 3, "stale generation ignored")
    }

    func testUnitS01A05_revocationClearsEverything() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 2)
        fixture.show(ids)
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        fixture.authorizer.status = .denied
        fixture.store.didBecomeActive()
        XCTAssertEqual(fixture.store.screen, .denied)
        XCTAssertEqual(fixture.store.cachedImageCount, 0)
        XCTAssertEqual(fixture.store.assets.count, 0)
        XCTAssertEqual(fixture.store.activeRequestCount, 0)
        XCTAssertEqual(fixture.source.deactivations, 1)

        fixture.store.apply(LibrarySnapshot(generation: 1, assets: StaticAssetList(ids: ids), invalidated: []), epoch: 1)
        XCTAssertEqual(fixture.store.assets.count, 0, "late snapshot from a revoked activation ignored")
    }

    func testUnitS01A05_backgroundAndMemoryPressureDropDecodedImages() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 3)
        fixture.show(ids)
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        fixture.deliver(ids[1], .unavailable)
        fixture.store.thumbnailDisappeared(ids[0])
        fixture.store.didReceiveMemoryWarning()
        XCTAssertNil(fixture.store.image(for: ids[0]), "non-visible images purged on pressure")

        fixture.store.thumbnailAppeared(ids[0], at: 0)
        fixture.deliver(ids[0], .image(GalleryFixture.image(), degraded: false))
        fixture.store.didEnterBackground()
        XCTAssertEqual(fixture.store.cachedImageCount, 0)
        XCTAssertEqual(fixture.store.unavailableIDs, [ids[1]], "discovered availability is kept")
        fixture.store.didBecomeActive()
        XCTAssertGreaterThanOrEqual(fixture.loader.requestCount(for: ids[0]), 3, "visible cells reload on return")
    }
}
