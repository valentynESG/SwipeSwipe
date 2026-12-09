import XCTest

@testable import SwipeSwipe

/// Unit cases for S04 r1: queueing, the durable queue, Undo, and deletion through Photos; plus the S03
/// storage decision (Try Again after a failed migration). Synthetic identifiers and in-memory doubles.
@MainActor
final class PendingUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    // MARK: S04-A01 Queue

    func testUnitS04A01_leftSwipeQueuesInstallsUndoAndGoesToNextByDefault() async {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        fixture.open(3)
        await fixture.actions.swipeEnded(translation: CGSize(width: -90, height: 10))?.value
        XCTAssertEqual(fixture.queue.entries.map(\.assetID), [id(3)], "saved before moving on")
        XCTAssertEqual(fixture.pending.count, 1, "the badge count")
        XCTAssertTrue(fixture.actions.isQueued(id(3)))
        XCTAssertTrue(fixture.reviews.reviewed.isEmpty, "no review mark (S07-A63)")
        XCTAssertEqual(fixture.actions.undoRecord, .init(assetID: id(3), change: .queued), "a reversible entry")
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "next by default (S07-A02)")
        XCTAssertEqual(fixture.log.events.prefix(2), ["authorization", "inspect synthetic-3"])
        XCTAssertTrue(fixture.deletion.deleted.isEmpty, "queueing never deletes")
        XCTAssertEqual(fixture.feedback.successes, 1)
    }

    func testUnitS04A01_buttonFollowsTheSettingWithOppositeFallbackAndNoWrap() async {
        var fixture = ActionFixture(count: 5, reviewed: [1])
        fixture.start()
        fixture.actions.setAdvanceDirection(.next)
        XCTAssertEqual(fixture.queue.direction, .next, "the setting is saved")
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "next per setting")
        fixture.viewer.show(id(4))
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "next at the end falls back to previous, without wrapping")

        fixture.actions.setAdvanceDirection(.previous)
        fixture.viewer.show(id(0))
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(
            fixture.viewer.selectedID, id(1), "previous at the start falls back to next, one position (S07-A20)")
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(0), "one position back, onto a queued photo")
        XCTAssertEqual(fixture.pending.count, 4)

        // No neighbor at all: back to the grid.
        var single = ActionFixture(count: 1)
        single.start()
        single.open(0)
        await single.actions.perform(.queue)?.value
        XCTAssertEqual(single.viewer.route, .grid, "no candidate returns to the grid")
        XCTAssertNil(single.actions.failure, "no review notice (S07-A63)")
    }

    func testUnitS04A01_readOnlyMissingOrUnsavedPhotosAreNotQueued() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.deletion.checks[id(1)] = .readOnly
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .notDeletable, assetID: id(1), retry: nil))
        XCTAssertEqual(ActionFailureBanner.messageKey(.notDeletable), "action.error.notDeletable")
        fixture.deletion.checks[id(1)] = .missing
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.actions.failure?.problem, .photoMissing)

        fixture.deletion.checks[id(1)] = nil
        fixture.queue.failSaves = true
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .saveFailed, assetID: id(1), retry: .queue))
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "no move without a confirmed save")
        XCTAssertEqual(fixture.pending.count, 0)
        XCTAssertNil(fixture.actions.undoRecord)
        XCTAssertEqual(fixture.feedback.successes, 0)

        fixture.queue.failSaves = false
        await fixture.actions.retry()?.value
        XCTAssertEqual(fixture.pending.count, 1)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "next by default (S07-A02)")
    }

    // MARK: S04-A02 Undo, removal, restart and background

    func testUnitS04A02_undoRemovesTheRowInOneSaveAndReturnsToThePhoto() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.actions.undoRecord?.assetID, id(2), "a skip does not replace the Undo")

        fixture.log.events = []
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.log.events, ["remove synthetic-2 restore false"], "one save removes the row")
        XCTAssertEqual(fixture.pending.count, 0)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "returns to the affected photo")
        XCTAssertNil(fixture.actions.undoRecord)

        fixture.viewer.show(id(4))
        await fixture.actions.perform(.queue)?.value
        fixture.viewer.close()
        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.pending.contains(id(4)))
        XCTAssertEqual(fixture.viewer.route, .viewer, "from the grid too")
        XCTAssertEqual(fixture.viewer.selectedID, id(4))
        XCTAssertTrue(fixture.reviews.reviewed.isEmpty, "no review mark at any point (S07-A63)")
    }

    func testUnitS04A02_removingARowDropsItsUndo() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        fixture.pending.removeRow(id(1))
        XCTAssertEqual(fixture.pending.count, 0)
        XCTAssertNil(fixture.actions.undoRecord, "the token no longer describes the queue")

        await fixture.actions.perform(.queue)?.value
        fixture.queue.failSaves = true
        fixture.pending.removeRow(fixture.queue.entries[0].assetID)
        XCTAssertEqual(fixture.pending.failure?.problem, .saveFailed)
        XCTAssertEqual(fixture.pending.count, 1, "nothing changes without a save")
    }

    func testUnitS04A02_restartClearsUndoButKeepsQueueAndForegroundRevalidates() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.revalidateUndo()
        XCTAssertNotNil(fixture.actions.undoRecord, "back in the foreground, a valid token is kept")

        // The row left the queue outside the app's Undo, for example from another process path.
        _ = try? fixture.queue.removePending(id(2))
        fixture.pending.reload()
        fixture.actions.revalidateUndo()
        XCTAssertNil(fixture.actions.undoRecord, "an invalid token is dropped")

        await fixture.actions.perform(.queue)?.value
        let relaunched = PendingStore(store: fixture.queue, authorizer: fixture.authorizer, performer: fixture.deletion)
        let actions = ActionStore(
            viewer: fixture.viewer, pending: relaunched, authorizer: fixture.authorizer, mutator: fixture.favorites,
            deletion: fixture.deletion, store: fixture.reviews, feedback: fixture.feedback)
        XCTAssertNil(actions.undoRecord, "restart clears Undo")
        XCTAssertEqual(relaunched.queued.map(\.assetID), fixture.queue.entries.map(\.assetID), "the queue is kept")
    }

    // MARK: S04-A03 Review and delete selected

    func testUnitS04A03_reviewScreenChecksRowsAndKeepsUndeletableRowsWithReasons() async throws {
        let fixture = try await queuedFixture(count: 6, queue: [0, 1, 2, 3])
        fixture.deletion.checks[id(1)] = .readOnly
        fixture.deletion.checks[id(2)] = .missing
        fixture.deletion.checks[id(3)] = .deletable(isLive: true)
        await fixture.pending.present()?.value
        XCTAssertTrue(fixture.pending.isPresented)
        XCTAssertEqual(fixture.pending.selection, [id(0), id(3)], "deletable rows start selected")
        XCTAssertEqual(fixture.pending.status(of: id(1)), .readOnly)
        XCTAssertEqual(fixture.pending.status(of: id(2)), .missing)
        XCTAssertTrue(fixture.pending.selectionIncludesLive, "the Live Photo warning shows")
        fixture.pending.toggleSelection(id(1))
        XCTAssertFalse(fixture.pending.selection.contains(id(1)), "a read-only row cannot be selected")
        fixture.pending.toggleSelection(id(3))
        XCTAssertFalse(fixture.pending.selectionIncludesLive)
        fixture.pending.removeRow(id(2))
        XCTAssertEqual(fixture.pending.queued.map(\.assetID), [id(0), id(1), id(3)], "a missing row can be removed")
    }

    func testUnitS04A03_deleteRechecksAccessAndCapabilityJournalsFirstAndLocksSubmission() async throws {
        let fixture = try await queuedFixture(count: 6, queue: [0, 1, 2])
        await fixture.pending.present()?.value
        fixture.deletion.checks[id(1)] = .readOnly  // changed after the screen checked it
        fixture.deletion.holdDeletes = true
        fixture.log.events = []
        let task = fixture.pending.deleteSelected()
        await fixture.deletion.waitForHeldDelete()
        XCTAssertNil(fixture.pending.deleteSelected(), "a second press is ignored")
        let shown = fixture.viewer.selectedID
        XCTAssertFalse(fixture.actions.canAct, "review actions wait too")
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, shown)
        XCTAssertEqual(fixture.pending.phase, .systemInFlight)
        XCTAssertEqual(
            fixture.log.events,
            [
                "authorization", "inspect synthetic-0,synthetic-1,synthetic-2", "authorization",
                "record synthetic-0,synthetic-2", "delete synthetic-0,synthetic-2",
            ], "access, capability, access again, then the immutable ID set is journaled before Photos")
        fixture.deletion.releaseHeldDeletes()
        await task?.value
        XCTAssertEqual(fixture.pending.queued.map(\.assetID), [id(1)], "the read-only row stays")
        XCTAssertEqual(fixture.pending.status(of: id(1)), .readOnly)
        XCTAssertEqual(fixture.pending.deletedCount, 2)
        XCTAssertEqual(fixture.pending.lastDeleted, 2)
        XCTAssertEqual(fixture.pending.phase, .idle, "the lock is released")
    }

    func testUnitS04A03_noAccessOrNothingDeletableNeverAsksPhotos() async throws {
        let fixture = try await queuedFixture(count: 4, queue: [0])
        await fixture.pending.present()?.value
        fixture.authorizer.status = .denied
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.pending.failure, .init(problem: .accessNeeded, retry: .delete))
        XCTAssertEqual(PendingView.messageKey(.accessNeeded), "action.error.access")
        XCTAssertTrue(fixture.deletion.deleted.isEmpty)

        fixture.authorizer.status = .authorized
        fixture.deletion.checks[id(0)] = .missing
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.pending.failure, .init(problem: .nothingDeletable, retry: nil))
        XCTAssertTrue(fixture.deletion.deleted.isEmpty)
        XCTAssertTrue(fixture.queue.records.isEmpty, "nothing journaled")
        XCTAssertEqual(fixture.pending.count, 1)
    }

    // MARK: S04-A04 Cancel or failure

    func testUnitS04A04_cancelOrFailureKeepsRowsCountsZeroAndOffersTryAgain() async throws {
        let fixture = try await queuedFixture(count: 5, queue: [0, 1])
        await fixture.pending.present()?.value
        fixture.deletion.result = .cancelled
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.pending.failure, .init(problem: .cancelled, retry: .delete))
        XCTAssertEqual(PendingView.messageKey(.cancelled), "queue.error.cancelled")
        XCTAssertEqual(fixture.pending.queued.map(\.assetID), [id(0), id(1)], "the queue is intact")
        XCTAssertEqual(fixture.pending.queued.map(\.operationID), [nil, nil], "the rows are released")
        XCTAssertEqual(fixture.pending.selection, [id(0), id(1)], "the selection is kept")
        XCTAssertEqual(fixture.pending.deletedCount, 0, "zero deletions counted")
        XCTAssertNil(fixture.pending.lastDeleted)
        XCTAssertEqual(fixture.pending.phase, .idle)
        XCTAssertEqual(fixture.queue.records.map(\.status), ["released"])

        fixture.deletion.result = .failed
        await fixture.pending.retry()?.value
        XCTAssertEqual(fixture.pending.failure, .init(problem: .deletionFailed, retry: .delete))
        XCTAssertEqual(fixture.pending.deletedCount, 0)
        XCTAssertEqual(fixture.deletion.requests, 2, "each try asks Photos, which shows its confirmation")

        fixture.deletion.result = nil
        await fixture.pending.retry()?.value
        XCTAssertNil(fixture.pending.failure)
        XCTAssertEqual(fixture.pending.deletedCount, 2)
        XCTAssertEqual(fixture.pending.count, 0)
    }

    func testUnitS04A04_failedReleaseSaveKeepsRowsLockedUntilTryAgain() async throws {
        let fixture = try await queuedFixture(count: 4, queue: [0])
        await fixture.pending.present()?.value
        fixture.deletion.result = .cancelled
        fixture.queue.failFinish = true
        await fixture.pending.deleteSelected()?.value
        guard case .release(_, .cancelled)? = fixture.pending.failure?.retry else {
            return XCTFail("Try Again only releases the rows")
        }
        XCTAssertEqual(fixture.pending.deletedCount, 0)
        fixture.queue.failFinish = false
        fixture.pending.retry()
        XCTAssertEqual(fixture.pending.failure, .init(problem: .cancelled, retry: .delete))
        XCTAssertEqual(fixture.pending.queued.map(\.operationID), [nil])
        XCTAssertEqual(fixture.deletion.requests, 1, "Photos is not asked again")
    }

    // MARK: S04-A05 Confirmed once, interruption, Undo cleared

    func testUnitS04A05_successIsCreditedOnceAndClearsUndo() async throws {
        let fixture = try await queuedFixture(count: 6, queue: [0, 1])
        fixture.viewer.show(id(4))
        await fixture.actions.perform(.favorite)?.value
        XCTAssertNotNil(fixture.actions.undoRecord)
        await fixture.pending.present()?.value
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.pending.deletedCount, 2)
        XCTAssertEqual(
            fixture.actions.undoHistory.map(\.assetID), [id(4)],
            "a committed deletion drops only the deleted photos' entries (S07-A48)")
        let operationID = try XCTUnwrap(fixture.queue.records.first?.id)
        XCTAssertEqual(
            try fixture.queue.finishDeletion(operationID, outcome: .deleted([id(0), id(1)]), at: Date()), 0,
            "a second success report is not credited")
        fixture.pending.reload()
        XCTAssertEqual(fixture.pending.deletedCount, 2)
    }

    func testUnitS04A05_partialConfirmationCreditsOnlyConfirmedAndUnsavedResultRetriesLocally() async throws {
        let fixture = try await queuedFixture(count: 5, queue: [0, 1])
        await fixture.pending.present()?.value
        fixture.deletion.result = .deleted([id(0)])
        fixture.queue.failFinish = true
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.pending.failure?.problem, .resultNotSaved)
        XCTAssertEqual(fixture.pending.deletedCount, 0, "nothing credited until saved")
        XCTAssertNil(fixture.actions.undoRecord)
        fixture.queue.failFinish = false
        fixture.pending.retry()
        XCTAssertNil(fixture.pending.failure)
        XCTAssertEqual(fixture.pending.deletedCount, 1, "only the confirmed photo")
        XCTAssertEqual(fixture.pending.queued.map(\.assetID), [id(1)])
        XCTAssertEqual(fixture.deletion.requests, 1, "Photos is not asked again")
    }

    // MARK: S04-A05 Restart after an interrupted commit (real store, synthetic IDs)

    func testUnitS04A05_restartAfterInterruptedCommitReconcilesWithoutReplay() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PendingUnitTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let ids = [id(1), id(2)]
        let first = CoreDataLocalStore(directory: directory)
        try first.addPending(ids[0], previousReview: false, at: Date(timeIntervalSince1970: 1))
        try first.addPending(ids[1], previousReview: false, at: Date(timeIntervalSince1970: 2))
        try first.recordDeletion(UUID(), ids: ids, at: Date(timeIntervalSince1970: 3))
        // The process ends here, before Photos answers: the outcome is unknown.

        let deletion = FakeDeletion(log: EventLog())
        deletion.checks[ids[0]] = .missing
        let pending = PendingStore(
            store: CoreDataLocalStore(directory: directory),
            authorizer: FakeAuthorizer(status: .authorized),
            performer: deletion)
        XCTAssertEqual(pending.queued.map(\.assetID), ids, "the queue reopens after the restart")
        XCTAssertEqual(pending.queued.map(\.interrupted), [true, true])
        XCTAssertEqual(pending.queued.map(\.operationID), [nil, nil], "released from the unknown operation")

        await pending.present()?.value
        XCTAssertEqual(pending.status(of: ids[0]), .missing, "reconciled against Photos")
        XCTAssertEqual(pending.status(of: ids[1]), .deletable(isLive: false))
        XCTAssertEqual(pending.selection, [ids[1]])
        XCTAssertEqual(deletion.requests, 0, "no automatic replay")
        XCTAssertEqual(pending.deletedCount, 0, "a missing photo never implies success")

        pending.removeRow(ids[0])
        XCTAssertEqual(pending.queued.map(\.assetID), [ids[1]], "the missing row is removable")
        XCTAssertEqual(pending.deletedCount, 0)

        await pending.deleteSelected()?.value
        XCTAssertEqual(deletion.requests, 1, "only the user's press asks Photos again")
        XCTAssertEqual(pending.deletedCount, 1, "credited once, for the confirmed photo")
        XCTAssertTrue(pending.queued.isEmpty)
        XCTAssertEqual(CoreDataLocalStore(directory: directory).deletedTotal(), 1, "the total survives a restart")
    }

    // MARK: S07-A28 Full-screen preview from the queue screen

    func testUnitS07A28_previewTrashTogglesTheRowSelectionAndKeepsThePhotoQueued() async throws {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        for index in 1...3 { try fixture.pending.add(id(index), previousReview: false) }
        fixture.deletion.checks[id(3)] = .readOnly
        await fixture.pending.present()?.value
        XCTAssertEqual(fixture.pending.selection, [id(1), id(2)], "deletable rows start checked")

        let loader = fixture.viewerFixture.loader
        let preview = QueuePreviewStore(loader: loader)
        preview.show(id(1), pixelSize: PixelSize(width: 1170, height: 2532), placeholder: nil)
        let request = try XCTUnwrap(loader.viewerRequests.last)
        XCTAssertEqual(request.id, id(1), "that exact photo, through the offline viewer loader")
        XCTAssertNotEqual(request.token.rawValue & (1 << 62), 0, "preview tokens are their own")
        XCTAssertEqual(request.token.rawValue & (1 << 63), 0, "distinct from the viewer's")
        preview.receive(request.token, .image(GalleryFixture.image(), degraded: false))
        XCTAssertEqual(preview.phase, .localFinal)
        XCTAssertNotNil(preview.image)

        // Opening a checked photo, tapping twice, returning: the original checkbox and count.
        XCTAssertTrue(fixture.pending.selection.contains(id(1)))
        XCTAssertEqual(QueuePhotoPreview.symbol(selected: true), "trash.fill")
        XCTAssertEqual(QueuePhotoPreview.labelKey(selected: true), "queue.preview.deselect")
        fixture.pending.toggleSelection(id(1))
        XCTAssertFalse(fixture.pending.selection.contains(id(1)), "the first tap unchecks the row")
        XCTAssertEqual(fixture.pending.selection.count, 1, "Delete Selected (1)")
        XCTAssertEqual(QueuePhotoPreview.symbol(selected: false), "trash")
        XCTAssertEqual(QueuePhotoPreview.labelKey(selected: false), "queue.preview.select")
        fixture.pending.toggleSelection(id(1))
        XCTAssertEqual(fixture.pending.selection, [id(1), id(2)], "the second tap restores the checkbox")
        XCTAssertEqual(fixture.pending.selection.count, 2, "Delete Selected (2) again")
        XCTAssertEqual(fixture.pending.queued.map(\.assetID), [id(1), id(2), id(3)], "the photo stays queued")
        XCTAssertEqual(fixture.deletion.requests, 0, "nothing is deleted from the preview")

        // A read-only photo opens, but its trash button changes nothing.
        XCTAssertTrue(fixture.pending.isAccessible(id(3)))
        XCTAssertFalse(fixture.pending.isSelectable(id(3)))
        fixture.pending.toggleSelection(id(3))
        XCTAssertFalse(fixture.pending.selection.contains(id(3)))

        // Another photo: a late callback of the earlier request changes nothing; Back drops the image.
        preview.show(id(2), pixelSize: PixelSize(width: 1170, height: 2532), placeholder: nil)
        let second = try XCTUnwrap(loader.viewerRequests.last)
        preview.receive(request.token, .image(GalleryFixture.image(), degraded: false))
        XCTAssertNil(preview.image, "identity is checked on every callback")
        preview.close(id(1))
        XCTAssertEqual(preview.shownID, id(2), "closing an earlier preview leaves the shown one")
        preview.close(id(2))
        XCTAssertTrue(loader.cancelled.contains(second.token), "Back cancels the request")
        XCTAssertNil(preview.image)
        XCTAssertNil(preview.shownID)
        XCTAssertEqual(
            QueuePreviewStore.requestSize(for: PixelSize(width: 3000, height: 6000)),
            PixelSize(width: 2048, height: 4096), "capped as the viewer's")
    }

    // MARK: S07-A29 The preview's trash button closes it in either direction

    func testUnitS07A29_previewToggleReportsAChangeInBothDirectionsAndRefusesOtherwise() async throws {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        for index in 1...3 { try fixture.pending.add(id(index), previousReview: false) }
        fixture.deletion.checks[id(3)] = .readOnly
        await fixture.pending.present()?.value
        XCTAssertEqual(fixture.pending.selection, [id(1), id(2)])

        XCTAssertTrue(fixture.pending.toggleSelection(id(1)), "checked → unchecked closes the preview")
        XCTAssertEqual(fixture.pending.selection, [id(2)], "Delete Selected (1) on return")
        XCTAssertTrue(fixture.pending.toggleSelection(id(1)), "unchecked → checked closes the preview")
        XCTAssertEqual(fixture.pending.selection, [id(1), id(2)], "Delete Selected (2) on return")
        XCTAssertFalse(fixture.pending.toggleSelection(id(3)), "read-only: no change, the preview stays")
        XCTAssertFalse(fixture.pending.selection.contains(id(3)))
        XCTAssertEqual(fixture.pending.queued.map(\.assetID), [id(1), id(2), id(3)], "every photo stays queued")
        XCTAssertEqual(fixture.deletion.requests, 0, "nothing is deleted")
    }

    func testUnitS07A28_previewImageIgnoresSwipesAndSideTaps() {
        let view = ZoomingScrollView()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        func swipeRecognizers() -> [UIGestureRecognizer] {
            (view.gestureRecognizers ?? []).filter { $0 is UIPanGestureRecognizer && $0 !== view.panGestureRecognizer }
        }
        XCTAssertEqual(swipeRecognizers().filter(\.isEnabled).count, 1, "the viewer recognizes swipes")
        XCTAssertEqual(view.accessibilityCustomActions?.count, 2, "previous and next for VoiceOver")
        view.navigates = false
        XCTAssertTrue(swipeRecognizers().allSatisfy { !$0.isEnabled }, "no swipe is recognized in the preview")
        XCTAssertEqual(view.accessibilityCustomActions?.count ?? 0, 0, "no previous or next in the preview")
        XCTAssertTrue(view.pinchGestureRecognizer?.isEnabled ?? false, "zoom stays")
        view.navigates = true
        XCTAssertEqual(swipeRecognizers().filter(\.isEnabled).count, 1)
    }

    // MARK: S03 storage: a failed migration offers Try Again

    func testUnitS03_migrationFailureShowsTryAgainAndReloadsAfterRecovery() {
        let health = FakeStoreHealth(condition: .migrationFailed)
        let storage = StorageStore(health: health)
        var recovered = 0
        storage.onRecovered = { recovered += 1 }
        XCTAssertTrue(storage.showsMigrationError)
        health.next = .migrationFailed
        storage.retry()
        XCTAssertTrue(storage.showsMigrationError, "still failing: the message stays")
        XCTAssertEqual(recovered, 0)
        health.next = .ready
        storage.retry()
        XCTAssertFalse(storage.showsMigrationError)
        XCTAssertEqual(recovered, 1, "the app reads the saved state again")
        storage.retry()
        XCTAssertEqual(health.retries, 2, "nothing to retry once ready")

        let unreadable = StorageStore(health: FakeStoreHealth(condition: .unreadable))
        XCTAssertFalse(unreadable.showsMigrationError, "an unreadable store keeps the S02 behavior")
    }

    // MARK: Helpers

    /// A started fixture whose listed photos are queued, with the viewer back at photo 0.
    private func queuedFixture(count: Int, queue: [Int]) async throws -> ActionFixture {
        var fixture = ActionFixture(count: count)
        fixture.start()
        for index in queue {
            try fixture.queue.addPending(id(index), previousReview: false, at: Date(timeIntervalSince1970: Double(index)))
        }
        fixture.pending.reload()
        fixture.open(0)
        return fixture
    }
}

/// Unit cases for S07 r16: Cancel and Close on "Selected for Deletion" (S07-A67), the row metadata and gallery
/// shortcut (S07-A68), the sort loader (S07-A69) and the Analytics rows (S07-A64).
@MainActor
final class DeletionScreenUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    private func queued(_ count: Int, queue: Range<Int>) throws -> ActionFixture {
        var fixture = ActionFixture(count: count)
        fixture.start()
        for index in queue {
            try fixture.queue.addPending(id(index), previousReview: false, at: Date(timeIntervalSince1970: Double(index)))
        }
        fixture.pending.reload()
        return fixture
    }

    func testUnitS07A67_cancelUnchecksEveryRowOffscreenIncludedKeepsTheQueueAndNeverDeletes() async throws {
        let fixture = try queued(130, queue: 0..<120)
        await fixture.pending.present()?.value
        XCTAssertEqual(fixture.pending.selection.count, 120, "every deletable row starts checked")

        XCTAssertTrue(fixture.pending.cancelBatch())
        XCTAssertTrue(fixture.pending.selection.isEmpty, "all 120 rows, not only the visible ones")
        XCTAssertFalse(fixture.pending.isPresented, "Cancel closes the screen")
        XCTAssertEqual(fixture.pending.count, 120, "the queue and its badge count stay")
        XCTAssertEqual(fixture.queue.entries.count, 120)
        XCTAssertEqual(fixture.deletion.requests, 0, "Photos deletion is never called")

        await fixture.pending.present()?.value
        XCTAssertTrue(fixture.pending.selection.isEmpty, "reopening shows every checkbox unchecked")
        XCTAssertFalse(fixture.pending.canDelete, "Delete Selected is disabled at zero")
        XCTAssertEqual(fixture.deletion.requests, 0)
    }

    func testUnitS07A67_cancelWhileRowsAreCheckedLeavesNothingCheckedAndCloseKeepsCheckboxes() async throws {
        let fixture = try queued(10, queue: 0..<6)
        let task = fixture.pending.present()
        XCTAssertEqual(fixture.pending.phase, .checking)
        XCTAssertTrue(fixture.pending.cancelBatch())
        await task?.value
        XCTAssertTrue(fixture.pending.selection.isEmpty, "a check that finishes later reselects nothing")

        let other = try queued(10, queue: 0..<6)
        await other.pending.present()?.value
        XCTAssertTrue(other.pending.toggleSelection(id(2)))
        other.pending.isPresented = false
        await other.pending.present()?.value
        XCTAssertEqual(other.pending.selection.count, 5, "Close keeps every checkbox")
        XCTAssertFalse(other.pending.selection.contains(id(2)))
    }

    func testUnitS07A68_galleryShortcutOpensThePhotoAndSwitchesToAllPhotosWhenHidden() async throws {
        var fixture = try queued(10, queue: 0..<10)
        await fixture.pending.present()?.value
        XCTAssertTrue(fixture.pending.toggleSelection(id(4)))
        fixture.store.setScope(.latest(3))
        fixture.viewerFixture.publish(invalidated: [])
        XCTAssertNil(fixture.store.assets.index(of: id(8)), "hidden by the scope")

        fixture.actions.showInGallery(id(8))
        XCTAssertFalse(fixture.pending.isPresented, "the screen closes as Close does")
        XCTAssertEqual(fixture.store.scope, .all, "All Photos")
        fixture.viewerFixture.publish(invalidated: [])
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertEqual(fixture.viewer.selectedID, id(8), "that exact photo, by asset ID")
        XCTAssertEqual(fixture.store.scrollTarget?.id, id(8))
        XCTAssertEqual(fixture.pending.count, 10, "the queue is kept")
        XCTAssertEqual(fixture.pending.selection.count, 9, "and its checkboxes")

        fixture.viewer.close()
        fixture.actions.showInGallery(id(1))
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "a shown photo opens at once")
    }

    func testUnitS07A68_rowSizeAndDateAreReadOnceByAssetID() async throws {
        var fixture = try queued(10, queue: 0..<10)
        fixture.store.setScope(.latest(3))
        fixture.viewerFixture.publish(invalidated: [])
        let captured = Date(timeIntervalSince1970: 1_700_000_000)
        fixture.deletion.dates = [id(8): captured]
        fixture.deletion.estimates = [id(8): 2_500_000]

        await fixture.actions.loadMetadata(for: id(8))?.value
        XCTAssertEqual(fixture.actions.captureDate(of: id(8)), captured, "read from metadata when hidden")
        XCTAssertEqual(fixture.actions.size(of: id(8)), .known(2_500_000))
        XCTAssertNil(fixture.actions.loadMetadata(for: id(8)), "read once")
        XCTAssertEqual(fixture.deletion.dateReads, 1)
        XCTAssertEqual(MetadataRow.text(fixture.actions.size(of: id(8))), ByteText.text(2_500_000))

        await fixture.actions.loadMetadata(for: id(1))?.value
        XCTAssertEqual(fixture.actions.captureDate(of: id(1)), ViewerFixture.dated(10)[1].date, "the gallery's date")
        XCTAssertEqual(fixture.deletion.dateReads, 1, "no read for a shown photo")
        XCTAssertEqual(MetadataRow.text(fixture.actions.size(of: id(1))), "Unknown size")
        XCTAssertEqual(QueuePhotoPreview.symbol(selected: true), "trash.fill")
        XCTAssertEqual(QueuePhotoPreview.symbol(selected: false), "trash")
    }

    func testUnitS07A69_slowSortShowsTheLoaderKeepsTheGridAndAppliesOnlyTheLatest() async throws {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(30))
        fixture.start()
        fixture.store.sortLoaderDelay = 0.01
        let first = fixture.store.assets.id(at: 0)
        fixture.store.setSort(.oldestFirst)
        XCTAssertFalse(fixture.store.isSorting, "no loader for a quick sort")
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertTrue(fixture.store.isSorting, "a slow sort shows the loader")
        XCTAssertEqual(fixture.store.assets.id(at: 0), first, "the current grid stays")

        fixture.store.setSort(.largestFirst)
        fixture.publish(invalidated: [], order: .oldestFirst)
        XCTAssertEqual(fixture.store.assets.id(at: 0), first, "an older sort's result is not applied")
        XCTAssertTrue(fixture.store.isSorting)
        fixture.publish(invalidated: [], order: .largestFirst)
        XCTAssertFalse(fixture.store.isSorting, "cleared on completion")
        XCTAssertEqual(fixture.store.sort, .largestFirst)

        fixture.store.setSort(.newestFirst)
        fixture.store.setSort(.largestFirst)
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertFalse(fixture.store.isSorting, "back to the shown order cancels the wait")
    }

    func testUnitS07A64_analyticsRowsUseTheProfileRowStyle() {
        XCTAssertEqual(AnalyticsView.rowInsets, ProfileView.rowInsets)
        XCTAssertNotEqual(L10n.string("gallery.sorting"), "gallery.sorting")
        XCTAssertNotEqual(L10n.string("queue.showInGallery"), "queue.showInGallery")
        XCTAssertNotEqual(L10n.string("queue.cancel.hint"), "queue.cancel.hint")
    }
}

// MARK: Doubles

/// The in-memory queue, deletion journal and totals, with the store's rules and injectable failures.
@MainActor
final class FakeQueueStore: QueueStore {
    struct Record {
        let id: UUID
        let ids: [AssetID]
        var estimates: [AssetID: Int64] = [:]
        var status: String
    }

    let log: EventLog
    let reviews: FakeReviewStore
    var failSaves = false
    var failFinish = false
    private(set) var entries: [PendingEntry] = []
    private(set) var records: [Record] = []
    private(set) var total = 0
    private(set) var knownBytes: Int64 = 0
    private(set) var knownSizeCount = 0
    private(set) var direction: AdvanceDirection = .fallback

    init(log: EventLog, reviews: FakeReviewStore) {
        self.log = log
        self.reviews = reviews
    }

    func pendingEntries() -> [PendingEntry] { entries }

    func addPending(_ id: AssetID, previousReview: Bool, at date: Date) throws {
        if failSaves { throw LocalStoreUnavailable() }
        guard !entries.contains(where: { $0.assetID == id }) else { return }
        entries.append(
            PendingEntry(assetID: id, previousReview: previousReview, addedAt: date, operationID: nil, interrupted: false))
        reviews.reviewed.insert(id)
        log.events.append("add \(id.rawValue)")
    }

    func removePending(_ id: AssetID) throws -> Bool? {
        if failSaves { throw LocalStoreUnavailable() }
        guard let index = entries.firstIndex(where: { $0.assetID == id }) else { return nil }
        guard entries[index].operationID == nil else { throw LocalStoreUnavailable() }
        let previous = entries[index].previousReview
        entries.remove(at: index)
        if !previous { reviews.reviewed.remove(id) }
        log.events.append("remove \(id.rawValue) restore \(previous)")
        return previous
    }

    func clearAbandonedPending() throws -> Int {
        if failSaves { throw LocalStoreUnavailable() }
        let abandoned = entries.filter { $0.operationID == nil && !$0.interrupted }
        for entry in abandoned where !entry.previousReview { reviews.reviewed.remove(entry.assetID) }
        entries.removeAll { $0.operationID == nil && !$0.interrupted }
        log.events.append("clear \(abandoned.count)")
        return abandoned.count
    }

    /// Test setup: a row left by an interrupted deletion (S04-A05).
    func insertInterrupted(_ id: AssetID, previousReview: Bool) {
        entries.append(
            PendingEntry(assetID: id, previousReview: previousReview, addedAt: Date(), operationID: nil, interrupted: true))
        reviews.reviewed.insert(id)
    }

    func recordDeletion(_ operationID: UUID, ids: [AssetID], estimates: [AssetID: Int64], at date: Date) throws {
        if failSaves { throw LocalStoreUnavailable() }
        let wanted = Set(ids)
        guard entries.filter({ wanted.contains($0.assetID) && $0.operationID == nil }).count == wanted.count else {
            throw LocalStoreUnavailable()
        }
        entries = entries.map { relink($0, to: wanted.contains($0.assetID) ? operationID : $0.operationID) }
        records.append(Record(id: operationID, ids: ids, estimates: estimates, status: "pending"))
        log.events.append("record " + ids.map(\.rawValue).joined(separator: ","))
    }

    func finishDeletion(_ operationID: UUID, outcome: DeletionOutcome, at date: Date) throws -> Int {
        if failSaves || failFinish { throw LocalStoreUnavailable() }
        guard let index = records.firstIndex(where: { $0.id == operationID }) else { throw LocalStoreUnavailable() }
        guard records[index].status == "pending" else { return 0 }
        switch outcome {
        case let .deleted(ids):
            let confirmed = ids.intersection(records[index].ids)
            entries.removeAll { confirmed.contains($0.assetID) }
            entries = entries.map { $0.operationID == operationID ? relink($0, to: nil) : $0 }
            reviews.reviewed.subtract(confirmed)
            total += confirmed.count
            let known = confirmed.compactMap { records[index].estimates[$0] }
            knownBytes += known.reduce(0, +)
            knownSizeCount += known.count
            records[index].status = "succeeded"
            return confirmed.count
        case .released:
            entries = entries.map { $0.operationID == operationID ? relink($0, to: nil) : $0 }
            records[index].status = "released"
            return 0
        }
    }

    func deletionTotals() -> DeletionTotals {
        DeletionTotals(deletedCount: total, knownBytes: knownBytes, knownSizeCount: knownSizeCount)
    }
    func advanceDirection() -> AdvanceDirection { direction }

    func saveAdvanceDirection(_ direction: AdvanceDirection) throws {
        if failSaves { throw LocalStoreUnavailable() }
        self.direction = direction
    }

    private func relink(_ entry: PendingEntry, to operationID: UUID?) -> PendingEntry {
        PendingEntry(
            assetID: entry.assetID, previousReview: entry.previousReview, addedAt: entry.addedAt,
            operationID: operationID, interrupted: entry.interrupted)
    }
}

/// Photos deletion: every photo is deletable unless `checks` says otherwise. `delete` stands in for the
/// system confirmation and can be held in flight.
@MainActor
final class FakeDeletion: DeletionPerformer {
    let log: EventLog
    var checks: [AssetID: DeletionCheck] = [:]
    /// Known primary still estimates; missing keys are unknown (S05-A06).
    var estimates: [AssetID: Int64] = [:]
    /// `nil` deletes every requested photo.
    var result: DeletionResult?
    var holdDeletes = false
    private(set) var requests = 0
    private(set) var deleted: Set<AssetID> = []
    private var held: CheckedContinuation<Void, Never>?
    private var heldWaiters: [CheckedContinuation<Void, Never>] = []

    init(log: EventLog) { self.log = log }

    func inspect(_ ids: [AssetID]) async -> [AssetID: DeletionCheck] {
        log.events.append("inspect " + ids.map(\.rawValue).joined(separator: ","))
        var found: [AssetID: DeletionCheck] = [:]
        for id in ids { found[id] = checks[id] ?? .deletable(isLive: false) }
        return found
    }

    func byteEstimates(_ ids: [AssetID]) async -> [AssetID: Int64] {
        estimates.filter { ids.contains($0.key) }
    }

    /// Capture dates from metadata (S07-A68); counted so tests can prove one read per photo.
    var dates: [AssetID: Date] = [:]
    private(set) var dateReads = 0

    func creationDates(_ ids: [AssetID]) async -> [AssetID: Date] {
        dateReads += 1
        return dates.filter { ids.contains($0.key) }
    }

    func delete(_ ids: [AssetID]) async -> DeletionResult {
        requests += 1
        log.events.append("delete " + ids.map(\.rawValue).joined(separator: ","))
        if holdDeletes {
            await withCheckedContinuation { continuation in
                held = continuation
                heldWaiters.forEach { $0.resume() }
                heldWaiters = []
            }
        }
        let answer = result ?? .deleted(Set(ids))
        if case let .deleted(confirmed) = answer { deleted.formUnion(confirmed) }
        return answer
    }

    func waitForHeldDelete() async {
        guard held == nil else { return }
        await withCheckedContinuation { heldWaiters.append($0) }
    }

    func releaseHeldDeletes() {
        holdDeletes = false
        held?.resume()
        held = nil
    }
}

@MainActor
final class FakeStoreHealth: LocalStoreHealth {
    private(set) var condition: StoreCondition
    var next: StoreCondition = .ready
    private(set) var retries = 0

    init(condition: StoreCondition) { self.condition = condition }

    func retryOpen() -> StoreCondition {
        retries += 1
        condition = next
        return condition
    }
}
