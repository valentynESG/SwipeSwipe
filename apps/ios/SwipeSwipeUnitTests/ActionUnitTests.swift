import XCTest

@testable import SwipeSwipe

/// Unit cases for S03 r1: Skip, Favorite, one-level Undo and the shared reducer.
/// Synthetic identifiers only; Photos and the store are in-memory doubles.
@MainActor
final class ActionUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    // MARK: S03-A01 Skip

    func testUnitS03A01_skipMarksReviewedAdvancesKeepsGridAndPriorUndo() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        let undo = fixture.actions.undoRecord
        XCTAssertEqual(undo?.assetID, id(0))

        XCTAssertNil(fixture.actions.perform(.skip), "Skip finishes synchronously")
        XCTAssertEqual(fixture.reviews.reviewed, [id(0), id(1)], "saved before advancing")
        XCTAssertEqual(fixture.actions.reviewed, [id(0), id(1)])
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "advances to the next unreviewed photo")
        XCTAssertEqual(fixture.actions.undoRecord, undo, "Skip preserves the prior Undo")
        XCTAssertNotNil(fixture.store.assets.index(of: id(1)), "the skipped photo stays in the all-photo grid")
        XCTAssertEqual(fixture.favorites.writes.count, 1, "Skip never touches Photos")
        XCTAssertEqual(fixture.feedback.successes, 2)
    }

    func testUnitS03A01_skipPassesOverReviewedPhotosAndRightSwipeSkips() {
        var fixture = ActionFixture(count: 6, reviewed: [2, 3])
        fixture.start()
        fixture.open(1)
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 80, height: 12)))
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "reviewed photos 2 and 3 are passed over")
        XCTAssertTrue(fixture.actions.isReviewed(id(1)))
    }

    func testUnitS03A01_skipSaveFailureStaysWithRetryAndNoHaptic() {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.reviews.failSaves = true
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "no advance without a confirmed save")
        XCTAssertFalse(fixture.actions.isReviewed(id(1)))
        XCTAssertEqual(fixture.actions.failure, .init(problem: .saveFailed, assetID: id(1), retry: .skip))
        XCTAssertEqual(fixture.feedback.successes, 0)
        XCTAssertEqual(fixture.actions.phase, .idle)

        fixture.reviews.failSaves = false
        fixture.actions.retry()
        XCTAssertNil(fixture.actions.failure)
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        XCTAssertEqual(fixture.feedback.successes, 1)
    }

    // MARK: S03-A02 Favorite

    func testUnitS03A02_favoriteJournalsBeforePhotosThenReviewsAndAdvances() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        // Up favorites (S07-A04 r3).
        await fixture.actions.swipeEnded(translation: CGSize(width: 5, height: -90))?.value
        XCTAssertEqual(
            fixture.log.events,
            [
                "authorization", "read synthetic-1", "authorization", "intent favorite synthetic-1 false->true",
                "write synthetic-1 true", "finish succeeded mark synthetic-1",
            ], "permission, readback, permission again and intent come before the Photos change")
        XCTAssertEqual(fixture.favorites.flags[id(1)], true)
        XCTAssertTrue(fixture.actions.isReviewed(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        XCTAssertEqual(
            fixture.actions.undoRecord,
            .init(assetID: id(1), priorReviewed: false, change: .favorite(prior: false, intended: true)))
        XCTAssertEqual(fixture.feedback.successes, 1, "one haptic on accepted success")
        XCTAssertEqual(fixture.actions.phase, .idle)
    }

    func testUnitS03A02_alreadyFavoriteIsReviewedNoOpWithoutNewUndo() async {
        var fixture = ActionFixture(count: 5)
        fixture.favorites.flags[id(2)] = true
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        let undo = fixture.actions.undoRecord
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        await fixture.actions.perform(.skip)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(2))

        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.favorites.writes.count, 1, "no Photos change for an existing favorite")
        XCTAssertTrue(fixture.actions.isReviewed(id(2)))
        XCTAssertEqual(fixture.viewer.selectedID, id(3))
        XCTAssertEqual(fixture.actions.undoRecord, undo, "no new Undo; the prior one stays")
        XCTAssertEqual(fixture.reviews.intents.count, 1, "no intent is journaled for the no-op")
    }

    func testUnitS03A02_rejectionStaysWithRetryAndUnchangedReview() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.favorites.writeResult = .rejected
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "stays on the item")
        XCTAssertFalse(fixture.actions.isReviewed(id(1)), "review unchanged")
        XCTAssertNil(fixture.actions.undoRecord)
        XCTAssertEqual(fixture.actions.failure, .init(problem: .favoriteRejected, assetID: id(1), retry: .favorite))
        XCTAssertEqual(fixture.reviews.intents.map(\.status), ["failed"])
        XCTAssertEqual(fixture.feedback.successes, 0, "no haptic on failure")

        fixture.favorites.writeResult = .changed
        await fixture.actions.retry()?.value
        XCTAssertNil(fixture.actions.failure)
        XCTAssertTrue(fixture.actions.isReviewed(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        XCTAssertEqual(fixture.feedback.successes, 1)
    }

    func testUnitS03A02_missingPhotoOrRevokedAccessNeverWrites() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.favorites.missing.insert(id(1))
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .photoMissing, assetID: id(1), retry: nil))
        XCTAssertTrue(fixture.favorites.writes.isEmpty)

        fixture.favorites.missing = []
        fixture.authorizer.status = .denied
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.failure?.problem, .accessNeeded)
        XCTAssertTrue(fixture.favorites.writes.isEmpty, "permission is rechecked before each mutation")
        XCTAssertEqual(fixture.favorites.reads, [id(1)], "nothing is read from Photos without access")
        XCTAssertEqual(fixture.feedback.successes, 0)
    }

    func testUnitS03A02_accessRevokedWhilePhotosIsReadNeverWrites() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.authorizer.queued = [.authorized]
        fixture.authorizer.status = .denied
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.log.events, ["authorization", "read synthetic-1", "authorization"])
        XCTAssertEqual(fixture.actions.failure, .init(problem: .accessNeeded, assetID: id(1), retry: .favorite))
        XCTAssertTrue(fixture.favorites.writes.isEmpty)
        XCTAssertTrue(fixture.reviews.intents.isEmpty, "nothing is journaled without access")
        XCTAssertEqual(fixture.feedback.successes, 0)
    }

    func testUnitS03A02_notEditablePhotoOffersNoRetry() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.favorites.writeResult = .notEditable
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .favoriteRejected, assetID: id(1), retry: nil))
        XCTAssertEqual(fixture.reviews.intents.map(\.status), ["failed"])
        XCTAssertFalse(fixture.actions.isReviewed(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        XCTAssertEqual(fixture.feedback.successes, 0)
    }

    func testUnitS03A02_retryFromTheGridReopensThePhotoOrClears() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.favorites.holdWrites = true
        fixture.favorites.writeResult = .rejected
        let task = fixture.actions.perform(.favorite)
        await fixture.favorites.waitForHeldWrite()
        fixture.viewer.close()
        fixture.favorites.releaseHeldWrites()
        await task?.value
        XCTAssertEqual(fixture.viewer.route, .grid)
        XCTAssertEqual(fixture.actions.failure?.retry, .favorite)

        fixture.favorites.writeResult = .changed
        await fixture.actions.retry()?.value
        XCTAssertNil(fixture.actions.failure)
        XCTAssertEqual(fixture.favorites.flags[id(1)], true)
        XCTAssertTrue(fixture.actions.isReviewed(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "reopened, favorited, then advanced")

        // Zoomed, then closed while Photos works: Try Again on the grid still retries at fit scale.
        fixture.favorites.holdWrites = true
        fixture.favorites.writeResult = .rejected
        let zoomedTask = fixture.actions.perform(.favorite)
        await fixture.favorites.waitForHeldWrite()
        fixture.actions.setZoomed(true)
        fixture.viewer.close()
        fixture.favorites.releaseHeldWrites()
        await zoomedTask?.value
        XCTAssertEqual(fixture.actions.failure?.assetID, id(2))
        fixture.favorites.writeResult = .changed
        await fixture.actions.retry()?.value
        XCTAssertNil(fixture.actions.failure)
        XCTAssertEqual(fixture.favorites.flags[id(2)], true, "the reopened photo is retried, not silently cleared")
        XCTAssertEqual(fixture.viewer.selectedID, id(3))

        fixture.reviews.failSaves = true
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.actions.failure?.retry, .skip)
        fixture.actions.setZoomed(true)
        XCTAssertNil(fixture.actions.retry())
        XCTAssertNil(fixture.actions.failure, "a Try Again that cannot act is cleared, not left silent")
    }

    func testUnitS03A02_reviewSaveFailureAfterPhotosChangeKeepsUndoAndRetryReviews() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(0)
        fixture.reviews.failFinish = true
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(0))
        XCTAssertEqual(fixture.actions.failure?.problem, .saveFailed)
        XCTAssertEqual(fixture.actions.undoRecord?.assetID, id(0), "Photos holds the change, so it stays undoable")
        XCTAssertFalse(fixture.actions.isReviewed(id(0)))

        fixture.reviews.failFinish = false
        await fixture.actions.retry()?.value
        XCTAssertEqual(fixture.favorites.writes.count, 1, "the retry sees the favorite and only saves the review")
        XCTAssertTrue(fixture.actions.isReviewed(id(0)))
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
    }

    // MARK: S03-A03 Undo

    func testUnitS03A03_undoRestoresFlagAndReviewAndReturnsToPhoto() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.favorite)?.value
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, id(3))

        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], false, "former flag restored")
        XCTAssertFalse(fixture.actions.isReviewed(id(1)), "previous review state restored")
        XCTAssertFalse(fixture.reviews.reviewed.contains(id(1)))
        XCTAssertTrue(fixture.actions.isReviewed(id(2)), "the skip is not undone")
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "returns to the affected photo")
        XCTAssertNil(fixture.actions.undoRecord, "one level only")
        XCTAssertEqual(
            fixture.reviews.intents.map { "\($0.kind) \($0.prior)->\($0.intended) \($0.status)" },
            ["favorite false->true succeeded", "undoFavorite true->false succeeded"])
        XCTAssertEqual(fixture.feedback.successes, 3)
    }

    func testUnitS03A03_undoKeepsAnEarlierReviewAndWorksFromTheGrid() async {
        var fixture = ActionFixture(count: 2, reviewed: [1])
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.viewer.route, .grid)
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.viewer.route, .viewer, "Undo reopens the affected photo from the grid")
        XCTAssertEqual(fixture.viewer.selectedID, id(0))
        XCTAssertFalse(fixture.actions.isReviewed(id(0)))

        fixture.viewer.show(id(1))
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.undoRecord?.priorReviewed, true)
        await fixture.actions.undo()?.value
        XCTAssertTrue(fixture.actions.isReviewed(id(1)), "an earlier review is kept")
        XCTAssertEqual(fixture.favorites.flags[id(1)], false)
    }

    func testUnitS03A03_undoConflictOrMissingExplainsAndDropsUndo() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        fixture.favorites.flags[id(0)] = false  // changed in Photos meanwhile
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .undoConflict, assetID: id(0), retry: nil))
        XCTAssertNil(fixture.actions.undoRecord)
        XCTAssertEqual(fixture.favorites.writes.count, 1, "nothing is written on a mismatch")
        XCTAssertTrue(fixture.actions.isReviewed(id(0)), "review is left as it is")

        await fixture.actions.perform(.favorite)?.value
        fixture.favorites.missing.insert(id(1))
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.actions.failure?.problem, .undoConflict)
        XCTAssertNil(fixture.actions.undoRecord)
        XCTAssertEqual(fixture.favorites.writes.count, 2)
    }

    func testUnitS03A03_undoLocalWriteFailureKeepsStoredStateAndRetryCompletesOnlyTheLocalWrite() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.feedback.successes, 1)
        fixture.reviews.failFinish = true
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.favorites.flags[id(0)], false, "Photos is restored")
        XCTAssertNil(fixture.actions.undoRecord, "repeating the Undo in Photos is not safe")
        XCTAssertEqual(fixture.actions.failure?.problem, .undoNotSaved(reviewStillMarked: true))
        guard case .completeUndo(_, .clear(id(0))?)? = fixture.actions.failure?.retry else {
            return XCTFail("Try Again completes only the local write")
        }
        XCTAssertEqual(
            ActionFailureBanner.messageKey(.undoNotSaved(reviewStillMarked: true)), "action.error.undoNotSaved.reviewed")
        XCTAssertTrue(fixture.actions.isReviewed(id(0)), "the shown state is the stored state")
        XCTAssertTrue(fixture.reviews.reviewed.contains(id(0)))
        XCTAssertEqual(fixture.reviews.intents.map(\.status), ["succeeded", "pending"], "the Undo is not recorded")
        XCTAssertEqual(fixture.viewer.selectedID, id(0), "returns to the photo")
        XCTAssertEqual(fixture.feedback.successes, 1, "no haptic on failure")

        fixture.actions.retry()
        XCTAssertEqual(fixture.actions.failure?.problem, .undoNotSaved(reviewStillMarked: true), "still failing")
        fixture.reviews.failFinish = false
        fixture.actions.retry()
        XCTAssertNil(fixture.actions.failure)
        XCTAssertFalse(fixture.actions.isReviewed(id(0)), "previous review state restored")
        XCTAssertFalse(fixture.reviews.reviewed.contains(id(0)))
        XCTAssertEqual(fixture.reviews.intents.map(\.status), ["succeeded", "succeeded"], "recorded once complete")
        XCTAssertEqual(fixture.feedback.successes, 2, "one haptic once the Undo is complete")
        XCTAssertEqual(fixture.favorites.writes.count, 2, "Photos is not asked again")
    }

    func testUnitS03A03_dismissingAnUnsavedUndoRecordsNoSuccess() async {
        var fixture = ActionFixture(count: 4, reviewed: [1])
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        fixture.reviews.failFinish = true
        await fixture.actions.undo()?.value
        fixture.actions.dismissMessages()
        XCTAssertNil(fixture.actions.failure)
        XCTAssertNil(fixture.actions.retry(), "nothing left to retry")
        XCTAssertEqual(fixture.reviews.intents.map(\.status), ["succeeded", "pending"], "no successful Undo recorded")
        XCTAssertTrue(fixture.actions.isReviewed(id(0)), "the stored review is kept")
        XCTAssertFalse(fixture.actions.canUndo)
        XCTAssertEqual(fixture.feedback.successes, 1, "no success feedback")

        // A photo reviewed before the favorite: only the journal record remains, and the message says so.
        fixture.reviews.failFinish = false
        fixture.viewer.show(id(1))
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.undoRecord?.priorReviewed, true)
        fixture.reviews.failFinish = true
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.actions.failure?.problem, .undoNotSaved(reviewStillMarked: false))
        XCTAssertEqual(
            ActionFailureBanner.messageKey(.undoNotSaved(reviewStillMarked: false)), "action.error.undoNotSaved")
        guard case .completeUndo(_, nil)? = fixture.actions.failure?.retry else {
            return XCTFail("Try Again saves the journal record only")
        }
        XCTAssertTrue(fixture.actions.isReviewed(id(1)))
    }

    func testUnitS03A03_undoWithoutAccessOrOnAnUneditablePhotoNeverWritesAgain() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        fixture.authorizer.queued = [.authorized]
        fixture.authorizer.status = .denied
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .accessNeeded, assetID: id(0), retry: .undo))
        XCTAssertEqual(fixture.favorites.writes.count, 1)
        XCTAssertNotNil(fixture.actions.undoRecord)

        fixture.authorizer.status = .authorized
        fixture.favorites.writeResult = .notEditable
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .undoFailed, assetID: id(0), retry: nil))
        XCTAssertNil(fixture.actions.undoRecord, "an Undo that cannot succeed is dropped")
        XCTAssertEqual(fixture.favorites.flags[id(0)], true)
        XCTAssertEqual(fixture.feedback.successes, 1)
    }

    func testUnitS03A03_undoFailureKeepsRetryWhenSafe() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.favorite)?.value
        fixture.favorites.writeResult = .rejected
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.actions.failure, .init(problem: .undoFailed, assetID: id(0), retry: .undo))
        XCTAssertNotNil(fixture.actions.undoRecord)
        XCTAssertEqual(fixture.favorites.flags[id(0)], true)
        XCTAssertEqual(fixture.feedback.successes, 1, "no haptic on the failed undo")

        fixture.favorites.writeResult = .changed
        await fixture.actions.retry()?.value
        XCTAssertNil(fixture.actions.failure)
        XCTAssertEqual(fixture.favorites.flags[id(0)], false)
        XCTAssertEqual(fixture.viewer.selectedID, id(0))
    }

    // MARK: S03-A04 Gestures and the shared reducer

    // Unit-S03-A04 with the S07-A04 r3 mapping: left queues, right skips, up favorites, down returns.
    func testUnitS03A04_classifierUsesDominantAxisAndSixtyPointThreshold() {
        func intent(_ width: CGFloat, _ height: CGFloat) -> SwipeIntent? {
            SwipeClassifier.intent(for: CGSize(width: width, height: height))
        }
        XCTAssertEqual(intent(60, 0), .action(.skip))
        XCTAssertNil(intent(59.9, 0), "below threshold")
        XCTAssertEqual(intent(10, -60), .action(.favorite), "up favorites")
        XCTAssertEqual(intent(10, 60), .returnToGrid, "down returns to the grid")
        XCTAssertEqual(intent(90, 70), .action(.skip), "horizontal dominates")
        XCTAssertEqual(intent(70, -90), .action(.favorite), "vertical dominates")
        XCTAssertNil(intent(80, 80), "diagonal tie")
        XCTAssertNil(intent(80, -80.5), "within the tie tolerance")
        XCTAssertEqual(intent(61, 60), .action(.skip), "1 pt apart is not a tie")
        XCTAssertNil(intent(60.5, -60), "0.5 pt apart is a tie")
        XCTAssertEqual(intent(60, -61), .action(.favorite))
        XCTAssertNil(intent(0, 59), "short down")
        XCTAssertNil(intent(0, -59), "short up")
        XCTAssertEqual(intent(-120, 0), .action(.queue), "left queues (S04)")
        XCTAssertNil(intent(CGFloat.nan, 0))
    }

    func testUnitS03A04_zoomedScrubbingCancelledOrGridIgnoresActions() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.actions.perform(.skip)
        XCTAssertTrue(fixture.actions.reviewed.isEmpty, "no viewer, no action")

        fixture.open(1)
        fixture.actions.setZoomed(true)
        fixture.actions.swipeChanged(translation: CGSize(width: 90, height: 0))
        XCTAssertNil(fixture.actions.swipeHint)
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -90)))
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: 90)), "zoomed: down pans")
        XCTAssertEqual(fixture.viewer.route, .viewer)
        fixture.actions.perform(.skip)
        XCTAssertFalse(fixture.actions.canAct)
        fixture.actions.setZoomed(false)

        fixture.viewer.beginScrub()
        fixture.actions.perform(.skip)
        XCTAssertNil(fixture.actions.perform(.favorite))
        fixture.viewer.endScrub()

        fixture.actions.swipeChanged(translation: CGSize(width: 90, height: 0))
        XCTAssertEqual(fixture.actions.swipeHint, .action(.skip))
        fixture.actions.swipeCancelled()
        XCTAssertNil(fixture.actions.swipeHint)

        XCTAssertTrue(fixture.actions.reviewed.isEmpty)
        XCTAssertTrue(fixture.favorites.reads.isEmpty)
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        XCTAssertEqual(fixture.feedback.successes, 0)
    }

    func testUnitS03A04_busyIgnoresSecondActionAndHapticFiresOnce() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(0)
        fixture.favorites.holdWrites = true
        let task = fixture.actions.perform(.favorite)
        XCTAssertNotNil(task)
        await fixture.favorites.waitForHeldWrite()
        XCTAssertEqual(fixture.actions.phase, .systemInFlight)

        XCTAssertNil(fixture.actions.perform(.favorite))
        fixture.actions.perform(.skip)
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -100)))
        XCTAssertNil(fixture.actions.undo())
        XCTAssertFalse(fixture.actions.isReviewed(id(0)))
        XCTAssertEqual(fixture.favorites.writes.count, 1, "the second action is ignored")

        fixture.favorites.releaseHeldWrites()
        await task?.value
        XCTAssertEqual(fixture.feedback.successes, 1, "haptic once")
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        XCTAssertEqual(fixture.actions.reviewed, [id(0)])
    }

    func testUnitS03A04_leavingTheViewerDuringAFavoriteDoesNotReopenIt() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(0)
        fixture.favorites.holdWrites = true
        let task = fixture.actions.perform(.favorite)
        await fixture.favorites.waitForHeldWrite()
        fixture.viewer.close()
        fixture.favorites.releaseHeldWrites()
        await task?.value
        XCTAssertEqual(fixture.viewer.route, .grid)
        XCTAssertTrue(fixture.actions.isReviewed(id(0)))
        XCTAssertNil(fixture.actions.notice)
    }

    // MARK: S03-A05 End of review

    func testUnitS03A05_finalUnreviewedPhotoReturnsToGridWithoutLooping() {
        var fixture = ActionFixture(count: 3, reviewed: [0, 1])
        fixture.start()
        fixture.open(2)
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.route, .grid)
        XCTAssertEqual(fixture.actions.notice, .allReviewed)
        XCTAssertEqual(fixture.store.scrollTarget?.id, id(2), "the grid shows the last photo")
        XCTAssertEqual(
            (0..<fixture.store.assets.count).map(fixture.store.assets.id(at:)), [id(0), id(1), id(2)],
            "no review session: the grid keeps every photo in order")
    }

    func testUnitS03A05_endOfOrderWithEarlierUnreviewedPhotosDoesNotWrapAround() {
        var fixture = ActionFixture(count: 4, reviewed: [3])
        fixture.start()
        fixture.open(2)
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.route, .grid, "no wraparound to photo 0")
        XCTAssertEqual(fixture.actions.notice, .endReached)

        fixture.open(0)
        fixture.actions.perform(.skip)
        XCTAssertNil(fixture.actions.notice, "the next action clears the notice")
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
    }
}

// MARK: Doubles

/// Records the order of permission checks, Photos calls and journal writes across doubles.
@MainActor
final class EventLog {
    var events: [String] = []
}

/// An authorizer that logs each status read.
@MainActor
final class LoggingAuthorizer: PhotoAuthorizing {
    var status: PhotoAuthorization = .authorized
    /// Answers for the next reads, in order, before `status` applies again.
    var queued: [PhotoAuthorization] = []
    let log: EventLog

    init(log: EventLog) { self.log = log }

    func currentStatus() -> PhotoAuthorization {
        log.events.append("authorization")
        return queued.isEmpty ? status : queued.removeFirst()
    }

    func requestReadWrite() async -> PhotoAuthorization { status }
}

/// In-memory Photos favorite flags. Writes can be held in flight to test busy handling.
@MainActor
final class FakeFavorites: FavoriteMutator {
    let log: EventLog
    var flags: [AssetID: Bool] = [:]
    var missing: Set<AssetID> = []
    var writeResult: FavoriteWriting = .changed
    var holdWrites = false
    private(set) var reads: [AssetID] = []
    private(set) var writes: [(id: AssetID, value: Bool)] = []
    private var held: [(continuation: CheckedContinuation<FavoriteWriting, Never>, id: AssetID, value: Bool)] = []
    private var heldWaiters: [CheckedContinuation<Void, Never>] = []

    init(log: EventLog) { self.log = log }

    func readFavorite(_ id: AssetID) async -> FavoriteReading {
        reads.append(id)
        log.events.append("read \(id.rawValue)")
        if missing.contains(id) { return .missing }
        return .value(flags[id] ?? false)
    }

    func setFavorite(_ id: AssetID, to value: Bool) async -> FavoriteWriting {
        writes.append((id, value))
        log.events.append("write \(id.rawValue) \(value)")
        if holdWrites {
            return await withCheckedContinuation { continuation in
                held.append((continuation, id, value))
                heldWaiters.forEach { $0.resume() }
                heldWaiters = []
            }
        }
        return apply(id, value)
    }

    private func apply(_ id: AssetID, _ value: Bool) -> FavoriteWriting {
        if missing.contains(id) { return .missing }
        if writeResult == .changed { flags[id] = value }
        return writeResult
    }

    func waitForHeldWrite() async {
        guard held.isEmpty else { return }
        await withCheckedContinuation { heldWaiters.append($0) }
    }

    func releaseHeldWrites() {
        holdWrites = false
        let pending = held
        held = []
        for entry in pending {
            entry.continuation.resume(returning: apply(entry.id, entry.value))
        }
    }
}

/// An in-memory review store and journal with injectable save failures.
@MainActor
final class FakeReviewStore: ReviewStore {
    struct Entry {
        let operationID: UUID
        let kind: String
        let prior: Bool
        let intended: Bool
        var status: String
    }

    let log: EventLog
    var reviewed: Set<AssetID>
    var failSaves = false
    var failFinish = false
    private(set) var intents: [Entry] = []

    init(log: EventLog, reviewed: Set<AssetID>) {
        self.log = log
        self.reviewed = reviewed
    }

    func reviewedIDs() -> Set<AssetID> { reviewed }

    func setReviewed(_ id: AssetID, at date: Date) throws {
        if failSaves { throw LocalStoreUnavailable() }
        reviewed.insert(id)
    }

    func recordIntent(_ intent: FavoriteIntent, at date: Date) throws {
        if failSaves { throw LocalStoreUnavailable() }
        log.events.append(
            "intent \(intent.kind.rawValue) \(intent.assetID.rawValue) \(intent.priorFavorite)->\(intent.intendedFavorite)")
        intents.append(
            Entry(
                operationID: intent.operationID, kind: intent.kind.rawValue, prior: intent.priorFavorite,
                intended: intent.intendedFavorite, status: "pending"))
    }

    func finishIntent(_ operationID: UUID, outcome: IntentOutcome, review: ReviewChange?, at date: Date) throws {
        if failSaves || failFinish { throw LocalStoreUnavailable() }
        guard let index = intents.firstIndex(where: { $0.operationID == operationID }) else {
            throw LocalStoreUnavailable()
        }
        intents[index].status = outcome.rawValue
        switch review {
        case let .mark(id)?:
            reviewed.insert(id)
            log.events.append("finish \(outcome.rawValue) mark \(id.rawValue)")
        case let .clear(id)?:
            reviewed.remove(id)
            log.events.append("finish \(outcome.rawValue) clear \(id.rawValue)")
        case nil:
            log.events.append("finish \(outcome.rawValue)")
        }
    }
}

@MainActor
final class CountingFeedback: ActionFeedback {
    private(set) var successes = 0
    func actionSucceeded() { successes += 1 }
}

/// A viewer over `count` dated synthetic photos plus the action store and its doubles.
@MainActor
struct ActionFixture {
    var viewerFixture: ViewerFixture
    let log = EventLog()
    let authorizer: LoggingAuthorizer
    let favorites: FakeFavorites
    let reviews: FakeReviewStore
    let queue: FakeQueueStore
    let deletion: FakeDeletion
    let pending: PendingStore
    let feedback = CountingFeedback()
    let actions: ActionStore

    var viewer: ViewerStore { viewerFixture.viewer }
    var store: GalleryStore { viewerFixture.store }

    /// `exitDuration` is the card's exit time (S07-A05); zero by default, so tests do not wait.
    init(count: Int, reviewed: Set<Int> = [], exitDuration: TimeInterval = 0) {
        viewerFixture = ViewerFixture(entries: ViewerFixture.dated(count))
        authorizer = LoggingAuthorizer(log: log)
        favorites = FakeFavorites(log: log)
        reviews = FakeReviewStore(log: log, reviewed: Set(reviewed.map { GalleryFixture.id($0) }))
        queue = FakeQueueStore(log: log, reviews: reviews)
        deletion = FakeDeletion(log: log)
        pending = PendingStore(
            store: queue, authorizer: authorizer, performer: deletion,
            now: { Date(timeIntervalSince1970: 1_796_040_000) })
        actions = ActionStore(
            viewer: viewerFixture.viewer, pending: pending, authorizer: authorizer, mutator: favorites,
            deletion: deletion, store: reviews, feedback: feedback, now: { Date(timeIntervalSince1970: 1_796_040_000) },
            exitDuration: { exitDuration })
    }

    mutating func start() {
        viewerFixture.start()
    }

    func open(_ index: Int) {
        if viewer.route == .viewer {
            viewer.show(GalleryFixture.id(index))
        } else {
            viewer.open(GalleryFixture.id(index))
        }
        log.events = []
    }
}
