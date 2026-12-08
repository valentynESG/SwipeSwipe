import XCTest

@testable import SwipeSwipe

/// Unit cases for S07 r10: the Profile storage estimate (S07-A30) and Reset App Data (S07-A31). Synthetic
/// identifiers, in-memory doubles and an isolated temporary store; Photos is never reached.
@MainActor
final class ProfileUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    // MARK: S07-A30 Storage breakdown

    func testUnitS07A30_breakdownSplitsScreenshotsCountsUnknownAndListsTheLargest() {
        let samples = [
            StorageSample(id: id(1), isScreenshot: true, size: .known(300)),
            StorageSample(id: id(2), isScreenshot: false, size: .known(5_000)),
            StorageSample(id: id(3), isScreenshot: false, size: .unknown),
            StorageSample(id: id(4), isScreenshot: true, size: .unknown),
            StorageSample(id: id(5), isScreenshot: false, size: .known(5_000)),
            StorageSample(id: id(6), isScreenshot: false, size: .known(1_200)),
        ]
        let breakdown = StorageBreakdown.compute(samples, largestCount: 3)
        XCTAssertEqual(breakdown.screenshots, .init(count: 2, knownBytes: 300))
        XCTAssertEqual(breakdown.otherPhotos, .init(count: 4, knownBytes: 11_200))
        XCTAssertEqual(breakdown.knownBytes, 11_500, "the total counts known sizes only")
        XCTAssertEqual(breakdown.photoCount, 6)
        XCTAssertEqual(breakdown.unknownCount, 2)
        XCTAssertEqual(
            breakdown.largest,
            [.init(id: id(2), bytes: 5_000), .init(id: id(5), bytes: 5_000), .init(id: id(6), bytes: 1_200)],
            "largest first, ties by identifier, unknown sizes never listed")
        XCTAssertEqual(StorageBreakdown.compute([]), StorageBreakdown())
        XCTAssertEqual(StorageBreakdown.largestCount, 20)
    }

    func testUnitS07A30_estimateRunsOnlyOnDemandReportsProgressAndCancels() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        let estimator = FakeEstimator()
        let profile = ProfileStore(
            estimator: estimator, resetter: FakeResetter(), gallery: fixture.store, actions: fixture.actions,
            pending: fixture.pending)
        XCTAssertEqual(profile.estimate, .notStarted, "opening Profile reads nothing")
        XCTAssertEqual(estimator.calls, 0)

        profile.startEstimate()
        profile.startEstimate()
        await estimator.waitForCall(1)
        XCTAssertEqual(estimator.calls, 1, "one read at a time")
        XCTAssertEqual(profile.estimate, .running(done: 0, total: 0))
        estimator.report(128, 300)
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(profile.estimate, .running(done: 128, total: 300))

        // Cancel: the read stops and a late result is ignored.
        profile.cancelEstimate()
        XCTAssertEqual(profile.estimate, .notStarted)
        estimator.finish([StorageSample(id: id(1), isScreenshot: false, size: .known(1))])
        for _ in 0..<5 { await Task.yield() }
        XCTAssertTrue(estimator.sawCancellation, "the read's task was cancelled")
        XCTAssertEqual(profile.estimate, .notStarted, "a cancelled read never shows a result")

        // A fresh read finishes with the breakdown, kept in memory only.
        profile.startEstimate()
        await estimator.waitForCall(2)
        estimator.finish([
            StorageSample(id: id(1), isScreenshot: true, size: .known(10)),
            StorageSample(id: id(2), isScreenshot: false, size: .unknown),
        ])
        for _ in 0..<5 { await Task.yield() }
        guard case let .finished(breakdown) = profile.estimate else {
            return XCTFail("expected a finished estimate, got \(profile.estimate)")
        }
        XCTAssertEqual(breakdown.screenshots.count, 1)
        XCTAssertEqual(breakdown.unknownCount, 1)
    }

    // MARK: S07-A31 Reset App Data

    func testUnitS07A31_storeResetClearsEveryAppOwnedRecordInOneSave() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ProfileUnitTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = CoreDataLocalStore(directory: directory)
        store.saveSort(.oldestFirst)
        store.saveScope(.latest(50))
        store.saveColorHex("112233", for: .background)
        store.saveColorHex("445566", for: .delete)
        store.saveSwipeHintTextChoice(false)
        store.saveGuide(GuideDismissals(guide: true, tapHint: true))
        try store.saveAdvanceDirection(.previous)
        try store.setReviewed(id(1), at: Date(timeIntervalSince1970: 1))
        try store.addPending(id(2), previousReview: false, at: Date(timeIntervalSince1970: 2))
        try store.addPending(id(3), previousReview: false, at: Date(timeIntervalSince1970: 3))
        let operation = UUID()
        try store.recordDeletion(operation, ids: [id(3)], estimates: [id(3): 900], at: Date(timeIntervalSince1970: 4))
        _ = try store.finishDeletion(operation, outcome: .deleted([id(3)]), at: Date(timeIntervalSince1970: 5))
        store.flushWrites()
        XCTAssertEqual(store.deletionTotals().deletedCount, 1)

        try store.resetAppData()

        for reader in [store, CoreDataLocalStore(directory: directory)] {
            XCTAssertEqual(reader.readState(), LocalState(), "newest first, all photos, no resume")
            for role in ColorRole.allCases { XCTAssertNil(reader.readColor(role), "default \(role)") }
            XCTAssertNil(reader.readSwipeHintText(), "the swipe hint text is On again")
            XCTAssertEqual(reader.readGuideDismissals(), GuideDismissals(), "the guide shows again")
            XCTAssertEqual(reader.advanceDirection(), .fallback)
            XCTAssertTrue(reader.reviewedIDs().isEmpty)
            XCTAssertTrue(reader.pendingEntries().isEmpty)
            XCTAssertEqual(reader.deletionTotals(), DeletionTotals())
            XCTAssertTrue(reader.journal().isEmpty)
        }
    }

    func testUnitS07A31_resetIsRefusedWhileAFavoriteIsWithPhotosAndCancelChangesNothing() async throws {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        let resetter = FakeResetter()
        let estimator = FakeEstimator()
        let profile = ProfileStore(
            estimator: estimator, resetter: resetter, gallery: fixture.store, actions: fixture.actions,
            pending: fixture.pending)
        var resets = 0
        profile.onReset = { resets += 1 }

        // Cancelling the confirmation calls nothing: the state is the same.
        XCTAssertTrue(profile.canReset)
        XCTAssertEqual(resetter.calls, 0)

        fixture.open(2)
        fixture.favorites.holdWrites = true
        let task = fixture.actions.perform(.favorite)
        await fixture.favorites.waitForHeldWrite()
        XCTAssertTrue(profile.isMutationInFlight)
        XCTAssertFalse(profile.canReset, "the button is disabled")
        XCTAssertFalse(profile.reset(), "and the confirmation checks again")
        XCTAssertEqual(resetter.calls, 0)
        XCTAssertEqual(resets, 0)
        fixture.favorites.releaseHeldWrites()
        await task?.value

        // A failed save changes nothing.
        resetter.fails = true
        XCTAssertFalse(profile.reset())
        XCTAssertTrue(profile.resetFailed)
        XCTAssertEqual(resets, 0)
        profile.dismissResetFailure()

        // Confirmed: one reset, the stores are told, the estimate is dropped.
        resetter.fails = false
        profile.startEstimate()
        await estimator.waitForCall(1)
        XCTAssertTrue(profile.reset())
        XCTAssertEqual(resetter.calls, 2)
        XCTAssertEqual(resets, 1)
        XCTAssertEqual(profile.estimate, .notStarted)
        XCTAssertEqual(fixture.favorites.writes.count, 1, "no Photos request from the reset")
    }

    func testUnitS07A31_storesReturnToFirstLaunchDefaults() async throws {
        // Gallery: newest first, all photos, the grid scrolled to the top; nothing written.
        let state = FakeLocalState(LocalState(sort: .oldestFirst, resumeID: nil, scope: .latest(5)))
        let gallery = GalleryFixture(status: .authorized, sort: .oldestFirst, preferences: state)
        gallery.startBrowsing(count: 10)
        gallery.store.filter = .unavailable
        gallery.store.resetToDefaults()
        XCTAssertEqual(gallery.store.sort, .newestFirst)
        XCTAssertEqual(gallery.store.scope, .all)
        XCTAssertEqual(gallery.store.filter, .all)
        XCTAssertEqual(gallery.source.orders.last, .newestFirst)
        XCTAssertEqual(gallery.source.scopes.last, .all)
        XCTAssertTrue(state.sortWrites.isEmpty, "the cleared store stays empty")
        XCTAssertTrue(state.scopeWrites.isEmpty)
        gallery.store.apply(
            LibrarySnapshot(
                generation: 2, assets: StaticAssetList(ids: GalleryFixture.ids(10)), invalidated: [],
                order: .newestFirst, scope: .all))
        XCTAssertEqual(gallery.store.scrollTarget?.id, GalleryFixture.id(0), "back at the top")

        // Appearance: every color and the hint text read their defaults again.
        let storage = FakeAppearanceStorage(saved: "112233", colors: [.delete: "445566"], hintText: false)
        let appearance = AppearanceStore(storage: storage)
        XCTAssertFalse(appearance.showsSwipeHintText)
        let fresh = AppearanceStore(storage: FakeAppearanceStorage(saved: nil))
        storage.clearAll()
        appearance.reload()
        XCTAssertEqual(appearance.background, fresh.background)
        XCTAssertEqual(appearance.choices, fresh.choices)
        XCTAssertTrue(appearance.showsSwipeHintText)
        XCTAssertTrue(storage.colorWrites.isEmpty, "reload writes nothing")

        // Actions and queue: Undo, selection and messages are dropped.
        var fixture = ActionFixture(count: 6)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        XCTAssertNotNil(fixture.actions.undoRecord)
        fixture.actions.resetAfterAppDataReset()
        XCTAssertNil(fixture.actions.undoRecord, "Undo is dropped")
        XCTAssertNil(fixture.actions.failure)
        XCTAssertNil(fixture.pending.failure)
        XCTAssertNil(fixture.pending.lastDeleted)
    }
}

/// Holds each storage read until the test finishes it; a cancelled read returns `nil`.
@MainActor
final class FakeEstimator: StorageEstimating {
    private(set) var calls = 0
    private(set) var sawCancellation = false
    private var progress: (@Sendable (Int, Int) -> Void)?
    private var continuation: CheckedContinuation<[StorageSample]?, Never>?

    func storageSamples(
        known: [AssetID: ByteEstimate], progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> [StorageSample]? {
        calls += 1
        self.progress = progress
        let samples = await withCheckedContinuation { self.continuation = $0 }
        // A real reader stops between batches; this one notices when its result arrives.
        if Task.isCancelled {
            sawCancellation = true
            return nil
        }
        return samples
    }

    /// Waits until the `count`th read is waiting for its result.
    func waitForCall(_ count: Int) async {
        for _ in 0..<1_000 {
            if calls >= count, continuation != nil { return }
            await Task.yield()
        }
        XCTFail("read \(count) never started")
    }

    func report(_ done: Int, _ total: Int) { progress?(done, total) }

    func finish(_ samples: [StorageSample]?) {
        let pending = continuation
        continuation = nil
        pending?.resume(returning: samples)
    }
}

@MainActor
final class FakeResetter: AppDataResetting {
    private(set) var calls = 0
    var fails = false

    func resetAppData() throws {
        calls += 1
        if fails { throw CocoaError(.fileWriteUnknown) }
    }
}
