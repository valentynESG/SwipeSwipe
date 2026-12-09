import XCTest

@testable import SwipeSwipe

/// Unit cases for S07 r1: background palette and Settings, the sort and advance defaults, the swipe
/// mapping, the queue card, and the filmstrip regression. Synthetic identifiers and in-memory doubles.
@MainActor
final class AppearanceUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }

    // MARK: S07-A01 Background and palette

    func testUnitS07A01_presetsHexAndDefault() {
        XCTAssertEqual(BackgroundPreset.allCases.count, 6)
        XCTAssertEqual(BackgroundPreset.nearBlack.rgb.hex, "0E0E0E")
        XCTAssertEqual(BackgroundPreset.black.rgb.hex, "000000")
        XCTAssertEqual(BackgroundPreset.fallback, .nearBlack)
        XCTAssertEqual(Theme.backgroundRGB.hex, "0E0E0E", "the default surface")
        XCTAssertEqual(Set(BackgroundPreset.allCases.map(\.rgb.hex)).count, 6, "distinct swatches")
        XCTAssertEqual(RGB(hex: "#1a2B3c")?.hex, "1A2B3C")
        XCTAssertNil(RGB(hex: "12345"))
        XCTAssertNil(RGB(hex: "GG0000"))
        XCTAssertNil(RGB(hex: ""))
        XCTAssertEqual(RGB(red: 2, green: -1, blue: .nan).hex, "FF0000", "out-of-range channels are clamped")
        XCTAssertEqual(BackgroundPreset.matching(RGB(bytes: 0x0E, 0x0E, 0x0E)), .nearBlack)
        XCTAssertNil(BackgroundPreset.matching(RGB(bytes: 0x0E, 0x0E, 0x0F)))
    }

    /// Text colors meet 4.5:1 on every preset and on light, mid and saturated custom colors.
    func testUnitS07A01_paletteStaysReadableOnLightAndDarkBackgrounds() {
        let customs = [
            RGB.white, RGB(bytes: 0xF5, 0xF0, 0xE6), RGB(bytes: 0x77, 0x77, 0x77), RGB(bytes: 0x80, 0x80, 0x80),
            RGB(bytes: 0xFF, 0xD6, 0x00), RGB(bytes: 0x00, 0x7A, 0xFF), RGB(bytes: 0xFF, 0x00, 0x00),
            RGB(bytes: 0x00, 0xFF, 0x00),
        ]
        for background in BackgroundPreset.allCases.map(\.rgb) + customs {
            let palette = Palette(background: background)
            for (name, color) in [
                ("title", palette.titleRGB), ("secondary", palette.secondaryRGB), ("accent", palette.accentRGB),
                ("accentAlt", palette.accentAltRGB), ("danger", palette.dangerRGB),
            ] {
                XCTAssertGreaterThanOrEqual(
                    color.contrastRatio(against: background), Palette.minimumTextContrast,
                    "\(name) on \(background.hex)")
            }
        }
        XCTAssertTrue(Palette(background: .white).isLight)
        XCTAssertEqual(Palette(background: .white).colorScheme, .light)
        XCTAssertFalse(Palette.default.isLight)
        XCTAssertEqual(Palette.default.accentRGB, Theme.accentRGB, "vivid accents on the dark default")
    }

    func testUnitS07A01_appearanceDefaultsSelectsSavesAndIgnoresBadValues() {
        let empty = FakeAppearanceStorage(saved: nil)
        let store = AppearanceStore(storage: empty)
        XCTAssertEqual(store.background.hex, "0E0E0E", "no choice means Near Black")
        XCTAssertEqual(store.selectedPreset, .nearBlack)

        store.select(.forest)
        XCTAssertEqual(store.selectedPreset, .forest)
        XCTAssertEqual(store.palette, Palette(background: BackgroundPreset.forest.rgb), "applies at once")
        XCTAssertEqual(empty.writes, [BackgroundPreset.forest.rgb.hex], "saved locally")
        store.select(.forest)
        XCTAssertEqual(empty.writes.count, 1, "an unchanged choice is not written again")

        store.setCustom(RGB(red: 0.5, green: 0.25, blue: 0.75))
        XCTAssertNil(store.selectedPreset, "custom")
        XCTAssertEqual(store.background.hex, "8040BF")
        XCTAssertEqual(empty.writes.last, "8040BF", "the stored 8-bit form is what is shown")

        XCTAssertEqual(AppearanceStore(storage: FakeAppearanceStorage(saved: "8040BF")).background.hex, "8040BF")
        XCTAssertEqual(
            AppearanceStore(storage: FakeAppearanceStorage(saved: "not a color")).background.hex, "0E0E0E",
            "an unusable stored value means the default")
        XCTAssertEqual(AppearanceStore(storage: nil).background.hex, "0E0E0E")
    }

    // MARK: S07-A02 Advance default

    func testUnitS07A02_unsetGoesNextSavedPreviousIsHonoredWithBoundaryFallback() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        XCTAssertEqual(fixture.actions.advanceDirection, .next, "unset means next")
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        fixture.open(3)
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "next at the end falls back to the nearest previous")

        fixture.actions.setAdvanceDirection(.previous)
        XCTAssertEqual(fixture.queue.direction, .previous, "an explicit choice is saved")
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "previous honored, one position, even onto queued photo 1")
    }

    // MARK: S07-A04 Swipes and taps (r3)

    func testUnitS07A04_upFavoritesDownReturnsToGridUnchanged() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(1)
        await fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -120))?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], true, "up sets Favorite in Photos")
        XCTAssertEqual(fixture.viewer.selectedID, id(2))

        fixture.log.events = []
        let undo = fixture.actions.undoRecord
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: 120)))
        XCTAssertEqual(fixture.viewer.route, .grid, "down returns to the grid")
        XCTAssertNil(fixture.favorites.flags[id(2)], "the shown photo is unchanged")
        XCTAssertFalse(fixture.pending.contains(id(2)))
        XCTAssertEqual(fixture.actions.undoRecord, undo, "and so is the Undo")
        XCTAssertTrue(fixture.log.events.isEmpty, "nothing is read or written")
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "the grid brings this photo into view")
    }

    func testUnitS07A04_favoriteNeverUnfavorites() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.favorites.flags[id(1)] = true
        await fixture.actions.perform(.favorite)?.value
        fixture.open(1)
        await fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -90))?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], true)
        XCTAssertTrue(fixture.favorites.writes.isEmpty, "already a favorite: never written, never cleared")
    }

    /// A tap moves to the neighbor in the displayed order, reviewed or not, and changes nothing else.
    func testUnitS07A04_tapsShowNeighborsOnlyAndStopAtTheEnds() {
        XCTAssertEqual(NavigationTap.zone(x: 10, width: 390), .previous)
        XCTAssertEqual(NavigationTap.zone(x: 194, width: 390), .previous)
        XCTAssertEqual(NavigationTap.zone(x: 195, width: 390), .next)
        XCTAssertNil(NavigationTap.zone(x: 10, width: 0))
        XCTAssertNil(NavigationTap.zone(x: .nan, width: 390))

        var fixture = ActionFixture(count: 4, reviewed: [0])
        fixture.start()
        fixture.open(1)
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(0), "a reviewed photo is still a neighbor")
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(0), "no neighbor: stays on the first photo")
        fixture.actions.navigate(.next)
        fixture.actions.navigate(.next)
        fixture.actions.navigate(.next)
        XCTAssertEqual(fixture.viewer.selectedID, id(3))
        fixture.actions.navigate(.next)
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "no neighbor: stays on the last photo")
        XCTAssertTrue(fixture.log.events.isEmpty, "nothing is read or written")
        XCTAssertNil(fixture.actions.undoRecord)

        fixture.actions.setZoomed(true)
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "zoomed: taps do nothing")
        fixture.actions.setZoomed(false)
        fixture.viewer.beginScrub()
        fixture.actions.navigate(.previous)
        fixture.viewer.cancelScrub()
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "scrubbing: taps do nothing")
    }

    // MARK: S07-A05 Card (r3)

    func testUnitS07A05_cardFollowsEveryDirectionAndSettlesBack() {
        XCTAssertEqual(CardMotion.follow(CGSize(width: -40, height: 10)), CGSize(width: -40, height: 0))
        XCTAssertEqual(CardMotion.follow(CGSize(width: 40, height: 0)), CGSize(width: 40, height: 0))
        XCTAssertEqual(CardMotion.follow(CGSize(width: -10, height: 40)), CGSize(width: 0, height: 40))
        XCTAssertEqual(CardMotion.follow(CGSize(width: 5, height: -80)), CGSize(width: 0, height: -20), "up resisted")
        XCTAssertNil(CardMotion.follow(CGSize(width: 30, height: 30)), "a tie does not move the card")
        let size = CGSize(width: 390, height: 800)
        XCTAssertEqual(CardMotion.dragging(CGSize(width: -195, height: 0)).tilt(width: 390), -4, accuracy: 0.001)
        XCTAssertEqual(CardMotion.dragging(CGSize(width: 195, height: 0)).tilt(width: 390), 4, accuracy: 0.001)
        XCTAssertEqual(CardMotion.leaving(.left).tilt(width: 390), -CardMotion.maximumTilt, "capped")
        XCTAssertEqual(CardMotion.leaving(.right).tilt(width: 390), CardMotion.maximumTilt)
        XCTAssertLessThan(CardMotion.leaving(.left).offset(in: size).width, -390, "fully offscreen")
        XCTAssertGreaterThan(CardMotion.leaving(.right).offset(in: size).width, 390)
        XCTAssertEqual(CardMotion.leaving(.down).offset(in: size).height, 800)
        XCTAssertEqual(CardMotion.dragging(CGSize(width: 0, height: 400)).scale(height: 800), 0.75, accuracy: 0.001)
        XCTAssertEqual(CardMotion.dragging(CGSize(width: 0, height: -40)).scale(height: 800), 1)
        XCTAssertEqual(CardMotion.arriving(.next).offset(in: size).width, 390, "next comes in from the right")
        XCTAssertEqual(CardMotion.arriving(.previous).offset(in: size).width, -390)
        XCTAssertEqual(CardMotion.rest(animated: true).offset(in: size), .zero)

        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.actions.swipeChanged(translation: CGSize(width: -30, height: 2))
        XCTAssertEqual(fixture.actions.card, .dragging(CGSize(width: -30, height: 0)))
        XCTAssertEqual(fixture.actions.revealedNextID, id(2), "the next eligible photo shows underneath")
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: -30, height: 2)), "short")
        XCTAssertEqual(fixture.actions.card, .rest(animated: true), "settles back")
        XCTAssertEqual(fixture.viewer.selectedID, id(1))

        fixture.actions.swipeChanged(translation: CGSize(width: 50, height: 0))
        XCTAssertEqual(fixture.actions.card, .dragging(CGSize(width: 50, height: 0)), "right moves the card too")
        fixture.actions.swipeCancelled()
        XCTAssertEqual(fixture.actions.card, .rest(animated: true), "a cancelled drag settles back")

        fixture.actions.swipeChanged(translation: CGSize(width: 0, height: 50))
        XCTAssertEqual(fixture.actions.card, .dragging(CGSize(width: 0, height: 50)), "the viewer follows down")
        XCTAssertNil(fixture.actions.revealedNextID, "nothing is revealed for a vertical drag")
        fixture.actions.setZoomed(true)
        XCTAssertEqual(fixture.actions.card, .rest(animated: true), "zooming ends the drag")
    }

    func testUnitS07A05_acceptedQueueLeavesThenAdvancesOnceAfterTheWrite() async throws {
        var fixture = ActionFixture(count: 5, exitDuration: 0.3)
        fixture.start()
        fixture.open(1)
        fixture.actions.swipeChanged(translation: CGSize(width: -120, height: 0))
        let task = fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))
        XCTAssertNotNil(task)
        XCTAssertEqual(fixture.actions.card, .leaving(.left), "the card leaves at once")
        XCTAssertNil(fixture.actions.perform(.queue), "no duplicate during the transition")
        XCTAssertNil(fixture.actions.perform(.skip))
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0)))
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: 120)), "no exit mid-flight")
        fixture.actions.navigate(.next)
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "no tap mid-flight")

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(fixture.queue.entries.map(\.assetID), [id(1)], "the durable write is done")
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "but the viewer waits for the card")
        XCTAssertEqual(fixture.actions.card, .leaving(.left))

        await task?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "advances once")
        XCTAssertEqual(fixture.actions.card, .rest(animated: false), "the next photo appears in place")
        XCTAssertEqual(fixture.queue.entries.count, 1)
        XCTAssertEqual(fixture.feedback.successes, 1)
        XCTAssertTrue(fixture.deletion.deleted.isEmpty, "deletion still needs the queue confirmation")
    }

    func testUnitS07A05_skipLeavesRightThenAdvancesOnce() async {
        var fixture = ActionFixture(count: 5, exitDuration: 0.2)
        fixture.start()
        fixture.open(1)
        let task = fixture.actions.perform(.skip)
        XCTAssertNotNil(task, "the Skip button animates as the swipe does")
        XCTAssertEqual(fixture.actions.card, .leaving(.right))
        XCTAssertNil(fixture.actions.perform(.skip), "no duplicate during the transition")
        XCTAssertNil(fixture.actions.perform(.queue))
        await task?.value
        XCTAssertTrue(fixture.reviews.reviewed.isEmpty, "nothing is saved (S07-A63)")
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "advances once")
        XCTAssertEqual(fixture.actions.card, .rest(animated: false))
        XCTAssertEqual(fixture.feedback.successes, 1)
    }

    func testUnitS07A05_downDismissesAfterTheViewerFollowsAway() async {
        var fixture = ActionFixture(count: 5, exitDuration: 0.2)
        fixture.start()
        fixture.open(2)
        fixture.actions.swipeChanged(translation: CGSize(width: 0, height: 140))
        let task = fixture.actions.swipeEnded(translation: CGSize(width: 0, height: 140))
        XCTAssertEqual(fixture.actions.card, .leaving(.down))
        XCTAssertEqual(fixture.viewer.route, .viewer, "closes when the viewer has moved away")
        XCTAssertFalse(fixture.actions.canAct, "no action while dismissing")
        await task?.value
        XCTAssertEqual(fixture.viewer.route, .grid)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "the grid shows this photo")
        XCTAssertEqual(fixture.actions.card, .rest(animated: false))
        XCTAssertTrue(fixture.reviews.reviewed.isEmpty)
    }

    func testUnitS07A05_favoriteIsAcknowledgedThenTheNextPhotoArrives() async {
        var fixture = ActionFixture(count: 5, exitDuration: 0.2)
        fixture.start()
        fixture.open(1)
        let task = fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -120))
        XCTAssertTrue(fixture.actions.favoriteAcknowledged, "the heart shows at once")
        XCTAssertNil(fixture.actions.perform(.favorite), "no duplicate while Photos works")
        await task?.value
        XCTAssertFalse(fixture.actions.favoriteAcknowledged)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "moves on after Photos confirms")
        XCTAssertEqual(fixture.actions.card, .arriving(.next))
        fixture.actions.settleArrival()
        XCTAssertEqual(fixture.actions.card, .rest(animated: true))
        XCTAssertEqual(fixture.favorites.writes.count, 1)

        fixture.favorites.writeResult = .rejected
        await fixture.actions.perform(.favorite)?.value
        XCTAssertFalse(fixture.actions.favoriteAcknowledged, "a failure removes the heart")
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "and stays")
        XCTAssertEqual(fixture.actions.failure?.problem, .favoriteRejected)
    }

    /// Taps move in the swipe style (S07-A43): the card leaves toward the opposite side while the neighbor shows
    /// underneath, then the neighbor is the shown photo; nothing else changes.
    func testUnitS07A43_tapLeavesInTheSwipeStyleTowardItsDirection() async {
        var fixture = ActionFixture(count: 5, exitDuration: 0.05)
        fixture.start()
        fixture.open(2)
        let next = fixture.actions.navigate(.next)
        XCTAssertEqual(fixture.actions.card, .leaving(.left), "a right-side tap: the card leaves left")
        XCTAssertEqual(fixture.actions.revealedNextID, id(3), "the next photo shows underneath")
        XCTAssertNil(fixture.actions.navigate(.next), "a second tap waits for the move")
        await next?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(3))
        XCTAssertEqual(fixture.actions.card, .rest(animated: false))
        let previous = fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.actions.card, .leaving(.right))
        XCTAssertEqual(fixture.actions.revealedNextID, id(2))
        await previous?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "the filmstrip follows the selection")
        XCTAssertTrue(fixture.reviews.reviewed.isEmpty, "taps save nothing")
        XCTAssertTrue(fixture.actions.undoHistory.isEmpty)
        XCTAssertTrue(fixture.log.events.isEmpty, "nothing is read or written")
    }

    func testUnitS07A05_failedWriteRestoresTheCardAndShowsTheError() async {
        var fixture = ActionFixture(count: 4, exitDuration: 0.05)
        fixture.start()
        fixture.open(1)
        fixture.queue.failSaves = true
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.actions.card, .rest(animated: true), "the card comes back")
        XCTAssertEqual(fixture.actions.failure, .init(problem: .saveFailed, assetID: id(1), retry: .queue))
        XCTAssertEqual(fixture.viewer.selectedID, id(1))

        fixture.queue.failSaves = false
        fixture.deletion.checks[id(1)] = .readOnly
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(fixture.actions.card, .rest(animated: true))
        XCTAssertEqual(fixture.actions.failure?.problem, .notDeletable)
    }

    /// Zero exit time stands for Reduce Motion: nothing travels and every change is immediate.
    func testUnitS07A05_reduceMotionChangesImmediately() async {
        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(1)
        XCTAssertNil(fixture.actions.perform(.skip), "Skip is saved at once")
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        XCTAssertEqual(fixture.actions.card, .rest(animated: false))
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(3))
        XCTAssertEqual(fixture.actions.card, .rest(animated: false))
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.actions.card, .rest(animated: false), "no slide")
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: 120)))
        XCTAssertEqual(fixture.viewer.route, .grid, "closes at once")
    }

    // MARK: S07-A11 Action button state

    func testUnitS07A11_heartAndTrashFollowFavoriteAndQueueState() async {
        XCTAssertEqual(ActionBar.symbol(.favorite, active: true), "heart.fill")
        XCTAssertEqual(ActionBar.symbol(.favorite, active: false), "heart")
        XCTAssertEqual(ActionBar.symbol(.queue, active: true), "trash.fill")
        XCTAssertEqual(ActionBar.symbol(.queue, active: false), "trash")

        var fixture = ActionFixture(count: 5)
        fixture.start()
        // Photos reports photo 3 as a Favorite in the list.
        var entries = fixture.viewerFixture.entries
        entries[3].isFavorite = true
        fixture.viewerFixture.replaceEntries(entries, invalidated: [id(3)])
        XCTAssertTrue(fixture.actions.isFavorite(id(3)), "read from the library list")
        XCTAssertFalse(fixture.actions.isFavorite(id(1)))

        fixture.open(1)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertTrue(fixture.actions.isFavorite(id(1)), "filled at once, before Photos reports the change")
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        XCTAssertTrue(fixture.actions.isQueued(id(1)))
        XCTAssertTrue(fixture.actions.isFavorite(id(1)), "both at once")

        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.actions.isQueued(id(1)), "Undo empties the trash")
        XCTAssertTrue(fixture.actions.isFavorite(id(1)), "the favorite stays")

        // The owner unfavorites the photo in Photos: the change report replaces the app's knowledge.
        entries = fixture.viewerFixture.entries
        fixture.viewerFixture.replaceEntries(entries, invalidated: [id(1)])
        XCTAssertFalse(fixture.actions.isFavorite(id(1)))

        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        fixture.pending.removeRow(id(2))
        XCTAssertFalse(fixture.actions.isQueued(id(2)), "removing from the queue empties the trash")
    }

    // MARK: S07-A09 Header counts

    func testUnitS07A09_countsStayOnOneLineExactOrCompact() {
        let english = Locale(identifier: "en_US")
        XCTAssertEqual(HeaderCount.text(23_117, compact: false, locale: english), "23,117")
        XCTAssertEqual(HeaderCount.text(23_117, compact: true, locale: english), "23K")
        XCTAssertEqual(HeaderCount.text(1_234_567, compact: true, locale: english), "1.2M")
        XCTAssertEqual(HeaderCount.text(999, compact: true, locale: english), "999", "small counts stay exact")
        XCTAssertEqual(HeaderCount.text(0, compact: true, locale: english), "0")
        XCTAssertEqual(HeaderCount.text(-3, compact: false, locale: english), "0")
        XCTAssertEqual(HeaderCount.text(23_117, compact: false, locale: Locale(identifier: "de_DE")), "23.117")
        XCTAssertFalse(HeaderCount.text(23_117, compact: false, locale: english).contains(" "), "one token")
        XCTAssertEqual(
            L10n.format("progress.button", 23_117), "Progress: 23117 photos left to review",
            "VoiceOver reads the exact count")
    }

    // MARK: S07-A12 Cold start

    func testUnitS07A12_coldStartClearsTheQueueRestoringReviewsAndKeepsInterruptedRows() async {
        var fixture = ActionFixture(count: 6, reviewed: [2])
        fixture.start()
        for index in [1, 2] {
            fixture.open(index)
            await fixture.actions.perform(.queue)?.value
        }
        fixture.open(4)
        fixture.actions.perform(.skip)
        fixture.queue.insertInterrupted(id(5), previousReview: false)
        let totals = fixture.queue.deletionTotals()

        ColdStart.clearAbandonedQueue(fixture.queue)
        XCTAssertEqual(fixture.queue.entries.map(\.assetID), [id(5)], "only the interrupted row is left")
        XCTAssertFalse(fixture.reviews.reviewed.contains(id(1)), "an abandoned pick does not stay reviewed")
        XCTAssertTrue(fixture.reviews.reviewed.contains(id(2)), "a photo reviewed before queueing stays so")
        XCTAssertTrue(fixture.reviews.reviewed.contains(id(4)), "unrelated progress is kept")
        XCTAssertTrue(fixture.reviews.reviewed.contains(id(5)), "the interrupted row is untouched")
        XCTAssertEqual(fixture.queue.deletionTotals(), totals, "confirmed totals are kept")
        XCTAssertTrue(fixture.deletion.deleted.isEmpty, "nothing is deleted or replayed")
        XCTAssertEqual(fixture.deletion.requests, 0)

        fixture.queue.failSaves = true
        ColdStart.clearAbandonedQueue(fixture.queue)
        XCTAssertEqual(fixture.queue.entries.count, 1, "a failed save changes nothing")
    }

    // MARK: S07-A06 Filmstrip

    /// The observed cause: filmstrip cells are non-grid cells (index -1). A purge after a library change,
    /// such as the favorite Photos reports as a changed asset, dropped their images and never asked again,
    /// so the tiles stayed empty under the selection outline.
    func testUnitS07A06_filmstripTilesReloadAfterAChangeAndKeepTheirOwnImages() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 5)
        for id in ids.prefix(3) { fixture.store.thumbnailAppeared(id, at: -1) }
        for id in ids.prefix(3) { fixture.deliver(id, .image(GalleryFixture.image(), degraded: false)) }

        // A favorite: Photos reports the shown asset as changed.
        fixture.store.apply(LibrarySnapshot(generation: 2, assets: StaticAssetList(ids: ids), invalidated: [ids[1]]))
        XCTAssertNotNil(fixture.store.image(for: ids[0]), "untouched tiles keep their own image")
        XCTAssertNotNil(fixture.store.image(for: ids[2]))
        XCTAssertEqual(fixture.loader.requestCount(for: ids[1]), 2, "the changed tile is requested again")
        XCTAssertEqual(fixture.loader.requestCount(for: ids[0]), 1)
        fixture.deliver(ids[1], .image(GalleryFixture.image(), degraded: false))
        XCTAssertNotNil(fixture.store.image(for: ids[1]))

        // A generation gap or non-incremental change purges everything; every visible tile asks again.
        fixture.store.apply(LibrarySnapshot(generation: 4, assets: StaticAssetList(ids: ids), invalidated: []))
        for id in ids.prefix(3) {
            XCTAssertEqual(fixture.loader.requestCount(for: id), id == ids[1] ? 3 : 2, id.rawValue)
        }

        // A tile whose photo left the library is not requested and shows no other photo's image.
        let kept = Array(ids.dropFirst())
        fixture.store.apply(LibrarySnapshot(generation: 5, assets: StaticAssetList(ids: kept), invalidated: [ids[0]]))
        XCTAssertNil(fixture.store.image(for: ids[0]))
        XCTAssertEqual(fixture.loader.requestCount(for: ids[0]), 2, "a removed photo is not requested")
    }

    func testUnitS07A06_unavailableTileKeepsItsStateAndVisibleTilesAreEvictedLast() {
        let fixture = GalleryFixture(status: .authorized)
        let ids = fixture.startBrowsing(count: 3)
        fixture.store.thumbnailAppeared(ids[0], at: -1)
        fixture.deliver(ids[0], .unavailable)
        fixture.store.apply(LibrarySnapshot(generation: 2, assets: StaticAssetList(ids: ids), invalidated: [ids[2]]))
        XCTAssertEqual(fixture.store.phase(for: ids[0]), .unavailable, "a genuinely unavailable photo stays so")
        XCTAssertEqual(fixture.loader.requestCount(for: ids[0]), 1, "and is not retried automatically")

        let image = GalleryFixture.image(side: 10)
        var cache = ThumbnailCache(costLimit: image.byteCost * 2)
        cache.insert(image, for: ids[0])
        cache.insert(image, for: ids[1])
        XCTAssertEqual(cache.insert(image, for: ids[2], protecting: [ids[0]]), [ids[1]], "the hidden one goes first")
        XCTAssertTrue(cache.contains(ids[0]))
    }

    // MARK: S07-A07 Queue screen

    /// The checkbox only changes the next batch; the minus only takes the row out of the queue, keeping
    /// the photo in Photos; the selected count follows at once; nothing selected means no deletion.
    func testUnitS07A07_checkboxAndRemoveAreIndependent() async {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        for index in [1, 3, 5] {
            fixture.open(index)
            await fixture.actions.perform(.queue)?.value
        }
        await fixture.pending.present()?.value
        XCTAssertEqual(fixture.pending.selection, [id(1), id(3), id(5)], "deletable rows start selected")

        fixture.pending.toggleSelection(id(3))
        XCTAssertEqual(fixture.pending.selection.count, 2, "the count updates at once")
        XCTAssertTrue(fixture.pending.contains(id(3)), "deselecting keeps the row queued")
        XCTAssertEqual(fixture.pending.count, 3)

        fixture.pending.removeRow(id(1))
        XCTAssertFalse(fixture.pending.contains(id(1)), "removed from the queue")
        XCTAssertEqual(fixture.pending.selection, [id(5)], "and from the batch; other choices are kept")
        XCTAssertTrue(fixture.deletion.deleted.isEmpty, "removing never deletes from Photos")
        XCTAssertEqual(fixture.deletion.requests, 0)

        fixture.pending.toggleSelection(id(5))
        XCTAssertTrue(fixture.pending.selection.isEmpty)
        XCTAssertFalse(fixture.pending.canDelete, "Delete Selected (0) is disabled")
        XCTAssertNil(fixture.pending.deleteSelected())
        XCTAssertEqual(fixture.deletion.requests, 0)
        XCTAssertEqual(L10n.string("queue.remove"), "Remove from queue")
    }

    // MARK: S07-A08 Analytics (r3)

    func testUnitS07A08_analyticsReuseTotalsAndLabelAnEstimate() {
        var totals = DeletionTotals()
        XCTAssertEqual(DeletionTotalsRows.estimateText(totals), "Unknown")
        totals.deletedCount = 3
        totals.knownSizeCount = 2
        totals.knownBytes = 5_000_000
        XCTAssertTrue(DeletionTotalsRows.estimateText(totals).hasPrefix("About "), "labelled an estimate")
        XCTAssertEqual(totals.unknownSizeCount, 1, "the unknown-size line is shown")
        XCTAssertEqual(L10n.string("menu.analytics"), "Analytics")
        XCTAssertEqual(L10n.string("menu.settings"), "Settings")
        XCTAssertFalse(MenuDestination.drawer.contains(.analytics), "Analytics opens from Profile (S07-A37)")
        let footer = L10n.string("analytics.footer")
        XCTAssertTrue(footer.contains("estimate") && footer.contains("not disk space freed"), footer)
        XCTAssertTrue(footer.contains("confirmed"))
    }

    // MARK: S07-A13 Queued dot in the filmstrip

    /// The owner's check: queue one photo, scrub several thumbnails away and back, then Undo. The dot is
    /// keyed by asset ID, so it stays on the queued photo and goes with the Undo.
    func testUnitS07A13_dotFollowsTheQueueByAssetIDThroughScrubAndUndo() async {
        XCTAssertEqual(FilmstripView.markSide, 12, "a trash mark the heart's size since S07-A23")
        XCTAssertEqual(FilmstripView.accessibilityValue(position: "3 of 8", shownIsQueued: false), "3 of 8")
        XCTAssertEqual(
            FilmstripView.accessibilityValue(position: "3 of 8", shownIsQueued: true), "3 of 8, Queued for deletion")

        var fixture = ActionFixture(count: 8)
        fixture.start()
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        XCTAssertTrue(fixture.pending.contains(id(2)), "the dot appears at once")
        XCTAssertEqual(fixture.viewer.selectedID, id(3))

        fixture.viewer.beginScrub()
        fixture.viewer.moveScrub(itemOffset: 4)
        XCTAssertNotEqual(fixture.viewer.shownID, id(2))
        fixture.viewer.moveScrub(itemOffset: -1)
        fixture.viewer.endScrub()
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "back on the queued photo")
        XCTAssertEqual(fixture.pending.queuedIDs, [id(2)], "the dot stayed on this asset only")

        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.pending.contains(id(2)), "Undo removes the dot")
        XCTAssertTrue(fixture.pending.queuedIDs.isEmpty)

        // Removal from the queue screen, a cancelled prompt, then a confirmed deletion.
        fixture.open(4)
        await fixture.actions.perform(.queue)?.value
        fixture.open(5)
        await fixture.actions.perform(.queue)?.value
        fixture.pending.removeRow(id(4))
        XCTAssertFalse(fixture.pending.contains(id(4)), "removal clears the dot")
        await fixture.pending.present()?.value
        fixture.deletion.result = .cancelled
        await fixture.pending.deleteSelected()?.value
        XCTAssertTrue(fixture.pending.contains(id(5)), "a cancelled prompt keeps the dot")
        fixture.deletion.result = nil
        await fixture.pending.deleteSelected()?.value
        XCTAssertFalse(fixture.pending.contains(id(5)), "a confirmed deletion leaves the queue")
        // Photos then removes the asset, and with it the thumbnail.
        let remaining = fixture.viewerFixture.entries.filter { $0.id != id(5) }
        fixture.viewerFixture.replaceEntries(remaining, invalidated: [id(5)])
        XCTAssertNil(fixture.store.assets.index(of: id(5)))
    }

    // MARK: S07-A14 / A15 Gesture guide and tap hint

    /// The guide on the first opening, the tap hint only on a later one, both saved and kept across a
    /// restart; Show gesture guide clears both.
    func testUnitS07A14_guideThenTapHintOnLaterOpeningsAndBothSurviveARestart() {
        let storage = FakeGuideStorage()
        var blocking: [Bool] = []
        let guide = GuideStore(storage: storage)
        guide.onBlockingChanged = { blocking.append($0) }

        guide.viewerOpened()
        XCTAssertTrue(guide.showsGuide)
        XCTAssertFalse(guide.showsTapHint)
        XCTAssertEqual(blocking, [true], "input is blocked while the guide is open")
        guide.viewerOpened()
        XCTAssertEqual(blocking, [true], "the same opening is not counted twice")

        // Closed without "Got it": nothing saved, the guide shows again.
        guide.viewerClosed()
        XCTAssertEqual(blocking, [true, false])
        XCTAssertTrue(storage.saved.isEmpty)
        guide.viewerOpened()
        XCTAssertTrue(guide.showsGuide)

        guide.dismissGuide()
        XCTAssertFalse(guide.showsGuide)
        XCTAssertFalse(guide.showsTapHint, "never in the opening that showed the guide")
        XCTAssertEqual(blocking, [true, false, true, false])
        XCTAssertEqual(storage.saved.last, GuideDismissals(guide: true, tapHint: false))

        guide.viewerClosed()
        guide.viewerOpened()
        XCTAssertFalse(guide.showsGuide)
        XCTAssertTrue(guide.showsTapHint, "the next separate opening shows the tap hint")
        guide.viewerClosed()
        XCTAssertFalse(guide.showsTapHint)
        guide.viewerOpened()
        XCTAssertTrue(guide.showsTapHint, "until it is closed")
        guide.dismissTapHint()
        XCTAssertFalse(guide.showsTapHint)
        XCTAssertEqual(storage.saved.last, GuideDismissals(guide: true, tapHint: true))

        // A restart reads the saved dismissals: nothing shows.
        let restarted = GuideStore(storage: storage)
        restarted.viewerOpened()
        XCTAssertFalse(restarted.showsGuide)
        XCTAssertFalse(restarted.showsTapHint)

        // Settings › Show gesture guide: the next opening shows the guide, the one after the tap hint.
        restarted.viewerClosed()
        restarted.reset()
        XCTAssertEqual(storage.saved.last, GuideDismissals())
        restarted.viewerOpened()
        XCTAssertTrue(restarted.showsGuide)
        restarted.dismissGuide()
        restarted.viewerClosed()
        restarted.viewerOpened()
        XCTAssertTrue(restarted.showsTapHint)
    }

    /// The hints reuse the action bar's symbols and the viewer's accents.
    func testUnitS07A14_hintsUseTheViewerSymbolsAndColors() {
        XCTAssertEqual(GuideDirection.up.symbol, ActionBar.symbol(.favorite, active: false))
        XCTAssertEqual(GuideDirection.left.symbol, ActionBar.symbol(.queue, active: false))
        XCTAssertEqual(GuideDirection.right.symbol, ActionBar.symbol(.skip, active: false))
        XCTAssertEqual(GuideDirection.down.symbol, "arrow.down")
        XCTAssertEqual(GuideDirection.up.color(.default), Theme.accent)
        XCTAssertEqual(GuideDirection.left.color(.default), Theme.danger)
        XCTAssertEqual(GuideDirection.right.color(.default), Theme.accentAlt)
        XCTAssertEqual(GuideDirection.down.color(.default), Theme.title)
        // The chosen accents follow (S07-A27).
        let chosen = Palette(background: Theme.backgroundRGB, choices: ColorChoices(delete: RGB(bytes: 0xFF, 0x45, 0x3A)))
        XCTAssertEqual(GuideDirection.left.color(chosen), RGB(bytes: 0xFF, 0x45, 0x3A).color)
        XCTAssertEqual(SwipeHintView.color(.action(.queue), chosen), RGB(bytes: 0xFF, 0x45, 0x3A).color)
        XCTAssertEqual(GuideDirection.up.nudge.height, -12)
        XCTAssertEqual(GuideDirection.left.nudge.width, -12)
    }

    /// While the guide is open no swipe, tap, button, Undo or filmstrip input changes anything; after
    /// "Got it" the same photo is shown and acts normally.
    func testUnitS07A14_guideBlocksEveryPhotoInput() async {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        fixture.open(2)
        await fixture.actions.perform(.skip)?.value
        XCTAssertTrue(fixture.actions.canUndo)
        fixture.open(2)

        fixture.actions.inputBlocked = true
        fixture.viewer.inputBlocked = true
        XCTAssertFalse(fixture.actions.canAct)
        XCTAssertFalse(fixture.actions.canUndo)
        XCTAssertNil(fixture.actions.perform(.queue))
        XCTAssertNil(fixture.actions.perform(.favorite))
        fixture.actions.swipeChanged(translation: CGSize(width: -200, height: 0))
        XCTAssertNil(fixture.actions.swipeHint)
        XCTAssertEqual(fixture.actions.card, .rest(animated: false), "the card does not follow")
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: -200, height: 0)))
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: 0, height: 200)))
        fixture.actions.navigate(.next)
        XCTAssertNil(fixture.actions.undo())
        fixture.viewer.selectFromFilmstrip(id(4))
        fixture.viewer.beginScrub()
        XCTAssertNil(fixture.viewer.scrub)
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "the same photo")
        XCTAssertTrue(fixture.pending.queuedIDs.isEmpty, "nothing was queued")

        fixture.actions.inputBlocked = false
        fixture.viewer.inputBlocked = false
        XCTAssertTrue(fixture.actions.canAct)
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.pending.queuedIDs, [id(2)])
    }

    // MARK: S07-A16 to A18 Help and gesture practice

    func testUnitS07A16_menuListsHelpThirdWithAQuestionMark() {
        XCTAssertEqual(MenuDestination.drawer, [.profile, .settings, .help], "Profile, Settings, Help (S07-A37)")
        XCTAssertEqual(MenuDestination.help.symbol, "questionmark.circle")
        XCTAssertEqual(L10n.string("menu.profile"), "Profile")
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// The six steps advance only on the expected input, through the real reducer; other inputs work
    /// but wait; an early swipe down reopens the demo viewer; the last swipe down ends the session.
    func testUnitS07A17_practiceStepsFollowTheRealGestures() async {
        let session = PracticeSession(exitDuration: { 0 })
        var finished = 0
        session.onFinish = { finished += 1 }
        session.start()
        await waitUntil { session.viewer.route == .viewer }
        XCTAssertEqual(session.viewer.route, .viewer, "the first demo photo opens")
        XCTAssertEqual(session.gallery.assets.count, PracticeLibrary.photoCount)
        XCTAssertEqual(session.step, .tap)
        XCTAssertFalse(session.guide.showsGuide, "no first-use guide inside the practice")

        // A skip before its step works but does not advance.
        await session.actions.perform(.skip)?.value
        XCTAssertEqual(session.step, .tap)
        session.actions.navigate(.next)
        XCTAssertEqual(session.step, .queue)

        let queued = session.viewer.selectedID
        await session.actions.swipeEnded(translation: CGSize(width: -200, height: 0))?.value
        XCTAssertEqual(session.step, .undo)
        XCTAssertEqual(session.pending.queuedIDs, Set([queued].compactMap { $0 }), "the trash mark's queue")

        await session.actions.undo()?.value
        XCTAssertEqual(session.step, .skip)
        XCTAssertTrue(session.pending.queuedIDs.isEmpty)

        await session.actions.swipeEnded(translation: CGSize(width: 200, height: 0))?.value
        XCTAssertEqual(session.step, .favorite)
        let favorite = session.viewer.selectedID
        await session.actions.swipeEnded(translation: CGSize(width: 0, height: -200))?.value
        XCTAssertEqual(session.step, .close)
        if let favorite { XCTAssertTrue(session.actions.isFavorite(favorite), "the heart fills") }

        // Step 6: swipe down closes the viewer and ends the practice once.
        await session.actions.swipeEnded(translation: CGSize(width: 0, height: 200))?.value
        await waitUntil { finished > 0 }
        XCTAssertEqual(finished, 1)
        XCTAssertTrue(session.isFinished)
        session.finish()
        XCTAssertEqual(finished, 1, "Done after the end changes nothing")
    }

    func testUnitS07A17_earlySwipeDownReopensAndDoneExitsAtAnyStep() async {
        let session = PracticeSession(exitDuration: { 0 })
        var finished = 0
        session.onFinish = { finished += 1 }
        session.start()
        await waitUntil { session.viewer.route == .viewer }
        let shown = session.viewer.selectedID
        await session.actions.swipeEnded(translation: CGSize(width: 0, height: 200))?.value
        await waitUntil { session.viewer.route == .viewer }
        XCTAssertEqual(session.viewer.route, .viewer, "an early close reopens the demo viewer")
        XCTAssertEqual(session.viewer.selectedID, shown)
        XCTAssertEqual(finished, 0)
        session.finish()
        XCTAssertEqual(finished, 1)
        XCTAssertTrue(session.isFinished)
    }

    /// Practice data lives in its own library: it never deletes, never counts, and starts empty.
    func testUnitS07A18_practiceLibraryNeverDeletesOrCounts() async throws {
        let library = PracticeLibrary()
        let id = PracticeLibrary.id(1)
        let result = await library.delete([id])
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(library.deletionTotals(), DeletionTotals())
        XCTAssertTrue(library.reviewedIDs().isEmpty)
        try library.addPending(id, previousReview: false, at: Date())
        XCTAssertEqual(try library.removePending(id), false)
        XCTAssertTrue(library.reviewedIDs().isEmpty, "the earlier review state comes back")
        XCTAssertEqual(PracticeArt.photoSize(1).width > PracticeArt.photoSize(1).height, true, "a landscape photo")
        XCTAssertEqual(PracticeArt.photoSize(0).width < PracticeArt.photoSize(0).height, true, "a portrait photo")
        XCTAssertEqual(PracticeArt.scene(2, size: CGSize(width: 40, height: 30)).size, CGSize(width: 40, height: 30))
    }

    // MARK: S07-A19 to A22 (r7)

    /// A left swipe on a queued photo keeps it queued, adds no Undo or haptic, and steps once to the next photo in
    /// the viewer order, also onto a queued one; at the end it stays (S07-A44, amending S07-A19).
    func testUnitS07A44_leftSwipeOnAQueuedPhotoStepsToTheNextPhoto() async {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        fixture.open(2)
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "two new queueings, one step each")
        fixture.actions.navigate(.previous)
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        let history = fixture.actions.undoHistory
        let successes = fixture.feedback.successes

        fixture.actions.swipeChanged(translation: CGSize(width: -120, height: 0))
        XCTAssertEqual(fixture.actions.revealedNextID, id(3), "the next photo shows underneath, queued or not")
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "one step onto the queued neighbor")
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "two consecutive queued photos: one step each")
        XCTAssertEqual(fixture.pending.queuedIDs, [id(2), id(3)], "both stay queued")
        XCTAssertEqual(fixture.queue.entries.count, 2, "no new row")
        XCTAssertEqual(fixture.actions.undoHistory, history, "no new Undo")
        XCTAssertEqual(fixture.feedback.successes, successes, "no haptic")

        // No next photo: the card settles back on the same photo.
        fixture.open(5)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.navigate(.next)
        XCTAssertEqual(fixture.viewer.selectedID, id(5))
        fixture.actions.swipeChanged(translation: CGSize(width: -120, height: 0))
        XCTAssertNil(fixture.actions.revealedNextID, "nothing after the last photo")
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0)))
        XCTAssertEqual(fixture.viewer.selectedID, id(5), "the last photo stays")
        XCTAssertEqual(fixture.actions.card, .rest(animated: true))

        // Undo and removal still work.
        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.pending.contains(id(5)), "Undo removes the newest queueing")
        fixture.pending.removeRow(id(2))
        XCTAssertFalse(fixture.pending.contains(id(2)), "removal still works")
    }

    /// With motion, the animated step resolves its target before the card leaves and moves exactly once.
    func testUnitS07A44_animatedStepMovesOnceToTheTargetResolvedFirst() async {
        var fixture = ActionFixture(count: 5, exitDuration: 0.05)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        await fixture.actions.perform(.queue)?.value
        await fixture.actions.navigate(.previous)?.value
        await fixture.actions.navigate(.previous)?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        let task = fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))
        XCTAssertEqual(fixture.actions.card, .leaving(.left))
        XCTAssertEqual(fixture.actions.revealedNextID, id(2))
        XCTAssertNil(fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0)), "a second swipe waits")
        await task?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "exactly one step")
        XCTAssertEqual(fixture.actions.card, .rest(animated: false))
    }

    /// Each accepted swipe queues one photo and moves exactly one position, in both modes, through
    /// reviewed and queued neighbors, at the boundary, and from the order at the start of the action.
    func testUnitS07A20_consecutiveSwipesQueueOneAndMoveOneStep() async {
        var fixture = ActionFixture(count: 8, reviewed: [3])
        fixture.start()
        fixture.open(1)
        for expected in [2, 3, 4, 5] {
            await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
            XCTAssertEqual(fixture.viewer.selectedID, id(expected), "next: one step, reviewed photo 3 included")
        }
        XCTAssertEqual(fixture.pending.queuedIDs, Set([1, 2, 3, 4].map { id($0) }))
        XCTAssertEqual(fixture.feedback.successes, 4)

        fixture.actions.setAdvanceDirection(.previous)
        fixture.open(7)
        for expected in [6, 5] {
            await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
            XCTAssertEqual(fixture.viewer.selectedID, id(expected), "previous: one step")
        }
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "one step onto the already queued photo 4")
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(
            fixture.viewer.selectedID, id(5), "photo 4 is queued: one step to the next photo in the viewer order (S07-A44)")
        XCTAssertEqual(fixture.pending.count, 7, "photos 1 to 7 once each")

        fixture.open(0)
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "boundary: the opposite neighbor")

        // The neighbor is resolved by ID from the order at the start: a rebuild before the write lands
        // does not change where the viewer goes, and nothing moves a second time afterwards.
        var rebuilt = ActionFixture(count: 6)
        rebuilt.start()
        rebuilt.open(2)
        let task = rebuilt.actions.perform(.queue)
        rebuilt.viewerFixture.replaceEntries(Array(rebuilt.viewerFixture.entries.reversed()), invalidated: [])
        await task?.value
        XCTAssertEqual(rebuilt.viewer.selectedID, id(3), "the neighbor from the start of the action")
        rebuilt.pending.reload()
        rebuilt.viewerFixture.replaceEntries(rebuilt.viewerFixture.entries, invalidated: [])
        XCTAssertEqual(rebuilt.viewer.selectedID, id(3), "a reload or rebuild never advances again")
        XCTAssertEqual(rebuilt.pending.count, 1)
    }

    /// The jitter cause: at fit scale every rendition is centered, whatever its aspect ratio.
    func testUnitS07A21_everyRenditionIsCenteredAtFitScale() {
        let view = ZoomingScrollView()
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        view.layoutIfNeeded()
        func render(_ size: CGSize) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in }
        }
        let shapes = [CGSize(width: 400, height: 300), CGSize(width: 300, height: 500), CGSize(width: 40, height: 40)]
        for (number, shape) in shapes.enumerated() {
            view.display(render(shape), identity: AssetID(rawValue: "photo-\(number)"))
            XCTAssertEqual(view.contentOffset.x, -view.contentInset.left, accuracy: 0.5, "\(shape)")
            XCTAssertEqual(view.contentOffset.y, -view.contentInset.top, accuracy: 0.5, "\(shape)")
            // A sharper rendition of the same photo, another shape: still centered.
            view.display(render(CGSize(width: shape.width * 3, height: shape.height * 2)), identity: AssetID(rawValue: "photo-\(number)"))
            XCTAssertEqual(view.contentOffset.x, -view.contentInset.left, accuracy: 0.5)
            XCTAssertEqual(view.contentOffset.y, -view.contentInset.top, accuracy: 0.5)
        }
    }

    /// One preview each side, small and offline-sized, shown at once on arrival and upgraded in place;
    /// callbacks for photos outside the window are discarded.
    func testUnitS07A21_neighborPreviewsShowAtOnceAndStaleCallbacksAreDiscarded() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(10), neighborPreviewRadius: 1)
        fixture.start()
        fixture.viewer.configureViewer(pixelSize: PixelSize(width: 1170, height: 2532))
        fixture.viewer.open(id(4))
        XCTAssertEqual(fixture.loader.viewerRequests.map(\.id), [id(4)], "nothing before the shown photo is final")
        fixture.deliverViewer(id(4), .image(GalleryFixture.image(side: 40), degraded: false))
        let neighbors = fixture.loader.viewerRequests.dropFirst()
        XCTAssertEqual(Set(neighbors.map(\.id)), [id(3), id(5)], "one before, one after")
        XCTAssertTrue(neighbors.allSatisfy { max($0.size.width, $0.size.height) <= 1024 }, "small previews")

        let preview = GalleryFixture.image(side: 30)
        guard let previousToken = fixture.loader.viewerToken(for: id(3)),
            let nextToken = fixture.loader.viewerToken(for: id(5))
        else { return XCTFail("no neighbor requests") }
        fixture.viewer.receiveNeighbor(previousToken, id(3), .image(preview, degraded: false))
        fixture.viewer.selectFromFilmstrip(id(3))
        XCTAssertTrue(fixture.viewer.shownImage === preview.image, "the cached preview shows at once")
        fixture.viewer.receiveViewer(
            fixture.loader.viewerToken(for: id(3)) ?? previousToken, .image(GalleryFixture.image(side: 5), degraded: true))
        XCTAssertTrue(fixture.viewer.shownImage === preview.image, "a smaller first delivery does not replace it")
        let final = GalleryFixture.image(side: 60)
        fixture.viewer.receiveViewer(fixture.loader.viewerToken(for: id(3)) ?? previousToken, .image(final, degraded: false))
        XCTAssertTrue(fixture.viewer.shownImage === final.image, "upgraded in place")

        // The window moved to 2 and 4: photo 5's preview is cancelled and its late callback discarded.
        XCTAssertTrue(fixture.loader.cancelled.contains(nextToken))
        fixture.viewer.receiveNeighbor(nextToken, id(5), .image(preview, degraded: false))
        XCTAssertNil(fixture.viewer.neighborPreviews[id(5)])
        fixture.viewer.close()
        XCTAssertTrue(fixture.viewer.neighborPreviews.isEmpty, "nothing is kept after closing")
    }

    /// The Favorite heart: green, apart from the queued dot, and spoken in the filmstrip.
    func testUnitS07A22_favoriteIsSpokenInTheFilmstripAndFollowsState() async {
        XCTAssertEqual(
            FilmstripView.accessibilityValue(position: "3 of 8", shownIsQueued: true, shownIsFavorite: true),
            "3 of 8, Queued for deletion, Favorite")
        XCTAssertEqual(FilmstripView.accessibilityValue(position: "3 of 8", shownIsQueued: false), "3 of 8")
        XCTAssertEqual(L10n.string("thumbnail.state.favorite"), "Favorite")

        var fixture = ActionFixture(count: 5)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertTrue(fixture.actions.isFavorite(id(1)), "the heart appears after Favorite")
        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.actions.isFavorite(id(1)), "and goes after Undo")
        var entries = fixture.viewerFixture.entries
        entries[3].isFavorite = true
        fixture.viewerFixture.replaceEntries(entries, invalidated: [id(3)])
        XCTAssertTrue(fixture.actions.isFavorite(id(3)), "a change made in Photos shows too")
    }

    // MARK: S07-A23 to A27 (r8)

    /// The filled trash button takes the photo out of the queue and stays; a left swipe on the same queued
    /// photo changes nothing; the outlined button queues and moves one position.
    func testUnitS07A24_filledTrashUnqueuesButLeftSwipeSteps() async {
        var fixture = ActionFixture(count: 6, reviewed: [2])
        fixture.start()
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        XCTAssertTrue(fixture.pending.contains(id(2)))
        XCTAssertEqual(fixture.feedback.successes, 1)

        // Left swipe: it stays queued and the viewer steps to the next photo (S07-A44).
        await fixture.actions.swipeEnded(translation: CGSize(width: -120, height: 0))?.value
        XCTAssertTrue(fixture.pending.contains(id(2)), "the swipe leaves it queued")
        XCTAssertEqual(fixture.viewer.selectedID, id(3))
        fixture.actions.navigate(.previous)
        XCTAssertNotNil(fixture.actions.undoRecord)

        // Filled button: out of the queue, same photo, Undo dropped.
        XCTAssertTrue(fixture.actions.removeShownFromQueue())
        XCTAssertFalse(fixture.pending.contains(id(2)), "out of the queue")
        XCTAssertEqual(fixture.pending.count, 0, "the queue count drops at once")
        XCTAssertTrue(fixture.queue.entries.isEmpty, "the row is gone from the store")
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "the photo stays open")
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertNil(fixture.actions.undoRecord, "not undoable; the old Undo no longer applies")
        XCTAssertEqual(fixture.feedback.successes, 2, "one haptic")
        XCTAssertTrue(fixture.favorites.writes.isEmpty, "Photos is never touched")
        XCTAssertFalse(fixture.actions.removeShownFromQueue(), "not queued: nothing to remove")

        // Outlined button again: queues and moves one position.
        await fixture.actions.perform(.queue)?.value
        XCTAssertTrue(fixture.pending.contains(id(2)))
        XCTAssertEqual(fixture.viewer.selectedID, id(3))
    }

    /// The hint text is On without a saved choice, for existing and new users; Off is saved and survives a
    /// new store (a relaunch); the hint keeps its icon either way.
    func testUnitS07A25_swipeHintTextDefaultsOnAndPersists() {
        XCTAssertTrue(AppearanceStore(storage: nil).showsSwipeHintText, "new user")
        let existing = FakeAppearanceStorage(saved: "0F2A1C")
        let store = AppearanceStore(storage: existing)
        XCTAssertTrue(store.showsSwipeHintText, "existing user without a saved choice")
        store.setShowsSwipeHintText(false)
        XCTAssertFalse(store.showsSwipeHintText, "applies at once")
        XCTAssertEqual(existing.hintText, false, "saved locally")
        XCTAssertFalse(AppearanceStore(storage: existing).showsSwipeHintText, "kept after a relaunch")
        XCTAssertEqual(AppearanceStore(storage: existing).background.hex, "0F2A1C", "other choices kept")
        AppearanceStore(storage: existing).setShowsSwipeHintText(true)
        XCTAssertEqual(existing.hintText, true)
        for hint in [SwipeIntent.action(.queue), .action(.skip), .action(.favorite), .returnToGrid] {
            XCTAssertFalse(SwipeHintView.symbol(hint).isEmpty, "the icon stays when the text is off")
        }
    }

    /// The practice opens demo photo 4 of 8 with both neighbors; the first queue works with either
    /// setting, advances the step only once queued, marks that photo and is what Undo restores.
    func testUnitS07A26_practiceFirstQueueWorksWithEitherDirection() async {
        for (direction, expected) in [(AdvanceDirection.next, 4), (.previous, 2)] {
            let session = PracticeSession(advanceDirection: direction, exitDuration: { 0 })
            session.start()
            await waitUntil { session.viewer.route == .viewer }
            let start = PracticeLibrary.id(PracticeSession.startIndex)
            XCTAssertEqual(session.viewer.selectedID, start, "demo photo 4 of 8")
            XCTAssertEqual(session.actions.advanceDirection, direction, "the user's setting, read only")
            XCTAssertNotNil(NavigationTap.previous.target(from: start, in: session.gallery.assets))
            XCTAssertNotNil(NavigationTap.next.target(from: start, in: session.gallery.assets))

            // Step 1, then back to the start photo for the queue step.
            session.actions.navigate(.next)
            XCTAssertEqual(session.step, .queue)
            session.actions.navigate(.previous)
            XCTAssertEqual(session.viewer.selectedID, start)
            XCTAssertTrue(session.actions.canAct, "nothing blocks the first swipe")
            await session.actions.swipeEnded(translation: CGSize(width: -200, height: 0))?.value
            XCTAssertEqual(session.step, .undo, "advanced only once the photo was queued")
            XCTAssertTrue(session.pending.contains(start), "the trash mark's queue")
            XCTAssertEqual(session.viewer.selectedID, PracticeLibrary.id(expected), "\(direction): one position")
            XCTAssertEqual(session.actions.undoRecord?.assetID, start, "ready for the Undo step")

            await session.actions.undo()?.value
            XCTAssertEqual(session.step, .skip)
            XCTAssertEqual(session.viewer.selectedID, start, "Undo returns to the queued demo photo")
            XCTAssertFalse(session.pending.contains(start))
            session.finish()
        }
    }

    /// Five colors, six presets each in one row that fits an iPhone 13; defaults are today's colors; a
    /// choice applies at once, is saved per color and used as chosen, with a low-contrast note.
    func testUnitS07A27_fiveColorsWithSixPresetsSavedPerColor() {
        XCTAssertEqual(ColorRole.allCases, [.background, .text, .favorite, .delete, .skip])
        for role in ColorRole.allCases {
            XCTAssertEqual(role.presets.count, 6, "\(role)")
            XCTAssertEqual(Set(role.presets.map(\.rgb.hex)).count, 6, "\(role): distinct")
            XCTAssertNotEqual(L10n.string(role.titleKey), role.titleKey)
            for preset in role.presets {
                XCTAssertNotEqual(L10n.string(preset.titleKey), preset.titleKey, "VoiceOver name for \(preset.titleKey)")
            }
        }
        XCTAssertLessThanOrEqual(6 * 44 + 5 * 8, 326, "one row inside the iPhone 13's inset-grouped row")

        let storage = FakeAppearanceStorage(saved: nil)
        let store = AppearanceStore(storage: storage)
        XCTAssertEqual(store.palette, Palette.default, "no saved choice: today's palette")
        XCTAssertEqual(store.color(.favorite), Theme.accentRGB)
        XCTAssertEqual(store.color(.delete), Theme.dangerRGB)
        XCTAssertEqual(store.color(.skip), Theme.accentAltRGB)
        XCTAssertEqual(store.color(.text), Theme.titleRGB)
        XCTAssertEqual(store.selectedPreset(.favorite)?.name, "green", "today's value is the first preset")

        let sky = ColorRole.favorite.presets[5]
        store.set(.favorite, to: sky.rgb)
        XCTAssertEqual(store.palette.accentRGB, sky.rgb, "applies at once")
        XCTAssertEqual(store.selectedPreset(.favorite), sky)
        store.set(.delete, to: RGB(bytes: 0xFF, 0x45, 0x3A))
        store.set(.skip, to: RGB(bytes: 0x22, 0xD3, 0xEE))
        store.set(.text, to: RGB(bytes: 0xFF, 0xF1, 0xDC))
        XCTAssertEqual(storage.colorWrites.map(\.role), [.favorite, .delete, .skip, .text], "one save per color")
        XCTAssertTrue(storage.writes.isEmpty, "the background is not rewritten")
        store.set(.favorite, to: sky.rgb)
        XCTAssertEqual(storage.colorWrites.count, 4, "an unchanged choice is not written again")

        let reopened = AppearanceStore(storage: storage)
        XCTAssertEqual(reopened.palette, store.palette, "kept after a relaunch")
        XCTAssertEqual(reopened.palette.dangerRGB.hex, "FF453A")
        XCTAssertEqual(reopened.palette.titleRGB.hex, "FFF1DC")

        // A chosen color is used as chosen, with a note when it is hard to see.
        let ink = ColorRole.text.presets[5]
        reopened.set(.text, to: ink.rgb)
        XCTAssertEqual(reopened.palette.titleRGB, ink.rgb)
        XCTAssertTrue(reopened.palette.isLowContrast(.text), "dark text on near black is noted")
        XCTAssertFalse(reopened.palette.isLowContrast(.favorite))
        XCTAssertEqual(reopened.palette.titleOnDark, Theme.title, "dark backings keep readable text")
        reopened.set(.background, to: RGB.white)
        XCTAssertFalse(reopened.palette.isLowContrast(.text), "ink reads on white")
        XCTAssertTrue(reopened.palette.isLight)
        for role in ColorRole.allCases { XCTAssertFalse(Palette.default.isLowContrast(role), "\(role) default") }

        // Sheets keep the fixed dark background with the chosen accents.
        XCTAssertEqual(reopened.sheetPalette.backgroundRGB, Theme.backgroundRGB)
        XCTAssertEqual(reopened.sheetPalette.accentRGB, sky.rgb)
        // The states stay apart by symbol whatever the colors (S07-A11).
        XCTAssertNotEqual(ActionBar.symbol(.queue, active: true), ActionBar.symbol(.queue, active: false))
        XCTAssertNotEqual(ActionBar.symbol(.favorite, active: true), ActionBar.symbol(.favorite, active: false))
    }

    // MARK: S07-A40 to A57 (r13)

    /// Smallest First: known sizes ascending, unknown last; Largest First descending, unknown last; the same
    /// stable tie-breaks (newest date, then identifier); both read sizes (S07-A40).
    func testUnitS07A40_smallestFirstAscendingUnknownLastWithStableTies() {
        let entries = [
            AssetEntry(id: id(0), date: Date(timeIntervalSince1970: 100)),
            AssetEntry(id: id(1), date: Date(timeIntervalSince1970: 200)),
            AssetEntry(id: id(2), date: Date(timeIntervalSince1970: 50)),
            AssetEntry(id: id(3), date: Date(timeIntervalSince1970: 300)),
            AssetEntry(id: id(4), date: Date(timeIntervalSince1970: 400)),
        ]
        let sizes: [AssetID: ByteEstimate] = [id(0): .known(5), id(1): .known(5), id(2): .known(10), id(3): .unknown]
        XCTAssertEqual(
            LibraryArrangement.arrange(entries, order: .smallestFirst, scope: .all, sizes: sizes).map(\.id),
            [id(1), id(0), id(2), id(4), id(3)], "ties by newest; unknown and unread last, newest first")
        XCTAssertEqual(
            LibraryArrangement.arrange(entries, order: .largestFirst, scope: .all, sizes: sizes).map(\.id),
            [id(2), id(1), id(0), id(4), id(3)])
        XCTAssertEqual(DisplayOrder(stored: "smallest"), .smallestFirst)
        XCTAssertTrue(DisplayOrder.smallestFirst.usesSizes)
        XCTAssertTrue(DisplayOrder.largestFirst.usesSizes)
        XCTAssertFalse(DisplayOrder.newestFirst.usesSizes)
        XCTAssertEqual(DisplayOrder.smallestFirst.titleKey, "sort.smallest")
    }

    /// The metadata row's size: the gallery's estimate, else one offline metadata read; "Unknown size" (S07-A41).
    func testUnitS07A41_viewerSizeIsReadOnceAndUnknownIsLabelled() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        fixture.deletion.estimates[id(1)] = 2_400_000
        XCTAssertNil(fixture.actions.size(of: id(1)), "nothing while it is read")
        await fixture.actions.loadSize(for: id(1))?.value
        XCTAssertEqual(fixture.actions.size(of: id(1)), .known(2_400_000))
        XCTAssertNil(fixture.actions.loadSize(for: id(1)), "read once")
        await fixture.actions.loadSize(for: id(2))?.value
        XCTAssertEqual(fixture.actions.size(of: id(2)), .unknown)
        XCTAssertEqual(MetadataRow.text(.unknown), "Unknown size")
        XCTAssertNil(MetadataRow.text(nil))
        XCTAssertEqual(MetadataRow.text(.known(2_400_000)), ByteText.text(2_400_000))
    }

    /// Favorite on a queued photo (S07-A45): Photos first, then out of the queue and reviewed, then the immediate
    /// next neighbor (not the first unreviewed one); one Undo entry restores both.
    func testUnitS07A45_favoriteOnAQueuedPhotoUnqueuesThenMovesToTheNextNeighbor() async {
        var fixture = ActionFixture(count: 6, reviewed: [3])
        fixture.start()
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        fixture.log.events = []

        await fixture.actions.toggleFavorite()?.value
        XCTAssertEqual(fixture.favorites.flags[id(2)], true)
        XCTAssertFalse(fixture.pending.contains(id(2)), "out of the deletion queue")
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "the immediate next neighbor")
        let write = fixture.log.events.firstIndex(of: "write \(id(2).rawValue) true")
        let remove = fixture.log.events.firstIndex { $0.hasPrefix("remove \(id(2).rawValue)") }
        XCTAssertNotNil(write)
        XCTAssertNotNil(remove)
        if let write, let remove { XCTAssertLessThan(write, remove, "Photos confirms before the queue changes") }
        XCTAssertEqual(
            fixture.actions.undoRecord?.change, .favoriteUnqueued(prior: false, queuedReview: false), "one entry")
        XCTAssertEqual(fixture.actions.undoHistory.count, 2)

        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.favorites.flags[id(2)], false, "the Favorite is undone")
        XCTAssertTrue(fixture.pending.contains(id(2)), "and the photo is queued again")
        XCTAssertEqual(fixture.pending.entry(id(2))?.previousReview, false, "with its earlier review state")
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.pending.contains(id(2)), "the second Undo reverses the queueing")
        XCTAssertTrue(fixture.actions.undoHistory.isEmpty)
    }

    /// A failed Favorite keeps the photo and the queue; a failed queue update keeps the Favorite, offers Retry for
    /// that update and moves only after it succeeds; with no next photo the viewer stays (S07-A45).
    func testUnitS07A45_failuresKeepStateAndRetryFinishesOnlyTheQueueUpdate() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.navigate(.previous)
        fixture.favorites.writeResult = .rejected
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.failure?.problem, .favoriteRejected)
        XCTAssertTrue(fixture.pending.contains(id(1)), "still queued")
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "still shown")
        XCTAssertEqual(fixture.actions.undoHistory.count, 1)

        fixture.favorites.writeResult = .changed
        fixture.queue.failSaves = true
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], true, "Photos holds the Favorite")
        XCTAssertEqual(
            fixture.actions.failure, .init(problem: .unqueueNotSaved, assetID: id(1), retry: .finishUnqueue(target: id(2))))
        XCTAssertTrue(fixture.pending.contains(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "no move before the update")
        fixture.queue.failSaves = false
        fixture.actions.retry()
        XCTAssertNil(fixture.actions.failure)
        XCTAssertFalse(fixture.pending.contains(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "then the move")
        XCTAssertEqual(fixture.favorites.writes.filter { $0.value }.count, 2, "Photos is not asked again by Retry")

        // The last photo: no next neighbor, so it stays.
        fixture.open(3)
        await fixture.actions.perform(.queue)?.value
        fixture.actions.navigate(.next)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertFalse(fixture.pending.contains(id(3)))
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "no next photo: stays")
    }

    /// A Favorite can be queued and deleted through the normal flow (S07-A46).
    func testUnitS07A46_favoriteDoesNotBlockQueueingOrDeletion() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(0)
        await fixture.actions.toggleFavorite()?.value
        XCTAssertTrue(fixture.actions.isFavorite(id(0)))
        fixture.actions.navigate(.previous)
        XCTAssertEqual(fixture.viewer.selectedID, id(0))
        await fixture.actions.perform(.queue)?.value
        XCTAssertTrue(fixture.pending.contains(id(0)), "a Favorite queues")
        await fixture.pending.present()?.value
        XCTAssertTrue(fixture.pending.selection.contains(id(0)), "and is selected")
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.deletion.deleted, [id(0)], "and is deleted after the system confirmation")
        XCTAssertFalse(fixture.actions.undoHistory.contains { $0.assetID == id(0) }, "deletion is never undone")
    }

    /// The heart toggles: filled sets Favorite off and stays; empty sets it on; swipe up only sets it (S07-A47).
    func testUnitS07A47_heartTogglesAndSwipeUpOnlySets() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(1)
        await fixture.actions.toggleFavorite()?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], true)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "on: moves as before")
        fixture.actions.navigate(.previous)
        await fixture.actions.toggleFavorite()?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], false, "the filled heart sets it off")
        XCTAssertFalse(fixture.actions.isFavorite(id(1)), "the badges follow at once")
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "and stays")
        XCTAssertEqual(fixture.actions.undoRecord?.change, .favorite(prior: true, intended: false))

        await fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -120))?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], true, "swipe up sets it")
        fixture.actions.navigate(.previous)
        let writes = fixture.favorites.writes.count
        await fixture.actions.swipeEnded(translation: CGSize(width: 0, height: -120))?.value
        XCTAssertEqual(fixture.favorites.flags[id(1)], true, "swipe up never clears it")
        XCTAssertEqual(fixture.favorites.writes.count, writes)
    }

    /// Repeated Undo walks back the session history, last in first out, from the viewer or the grid (S07-A48).
    func testUnitS07A48_repeatedUndoWalksBackTheSessionHistory() async {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        fixture.open(1)
        await fixture.actions.perform(.queue)?.value
        await fixture.actions.perform(.queue)?.value
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, id(4))
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.undoHistory.map(\.assetID), [id(1), id(2), id(4)], "Skip adds no entry")

        fixture.viewer.close()
        fixture.actions.revalidateUndo()
        XCTAssertEqual(fixture.actions.undoHistory.count, 3, "kept across screens and the foreground")
        await fixture.actions.undo()?.value
        XCTAssertEqual(fixture.favorites.flags[id(4)], false)
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "back to that photo")
        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.pending.contains(id(2)))
        XCTAssertEqual(fixture.viewer.selectedID, id(2))
        await fixture.actions.undo()?.value
        XCTAssertFalse(fixture.pending.contains(id(1)))
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        XCTAssertTrue(fixture.actions.undoHistory.isEmpty)
        XCTAssertFalse(fixture.actions.canUndo)
        XCTAssertNil(fixture.actions.undo())

        // A row removed on the queue screen drops only that photo's entries.
        await fixture.actions.perform(.queue)?.value
        await fixture.actions.perform(.queue)?.value
        fixture.pending.removeRow(id(1))
        XCTAssertEqual(fixture.actions.undoHistory.map(\.assetID), [id(2)])
        fixture.actions.resetAfterAppDataReset()
        XCTAssertTrue(fixture.actions.undoHistory.isEmpty, "Reset clears it")
    }

    /// Settings holds After Queueing; the drawer's Settings uses a gear; Appearance and Language are pages, not
    /// drawer entries (S07-A49, S07-A50).
    func testUnitS07A49_settingsGearAndPushedPages() {
        XCTAssertEqual(MenuDestination.settings.symbol, "gearshape")
        XCTAssertEqual(MenuDestination.drawer, [.profile, .settings, .help])
        XCTAssertFalse(MenuDestination.drawer.contains(.appearance))
        XCTAssertFalse(MenuDestination.drawer.contains(.language))
        XCTAssertEqual(AppLanguage.allCases.map(\.nativeName), ["English", "Українська"])
        XCTAssertEqual(PoweredByFooter.url?.absoluteString, "https://easysoftgroup.com")
    }

    /// With zero confirmed deletions the estimate reads zero, never "Unknown" (S07-A51).
    func testUnitS07A51_zeroDeletionsShowAZeroEstimate() {
        let zero = DeletionTotalsRows.estimateText(DeletionTotals())
        XCTAssertEqual(zero, ByteText.text(0))
        XCTAssertTrue(zero.contains("0"), zero)
        XCTAssertEqual(
            DeletionTotalsRows.estimateText(DeletionTotals(deletedCount: 2, knownBytes: 0, knownSizeCount: 0)),
            "Unknown", "deletions without a known size stay unknown")
    }

    /// The practice screen observes whether the demo viewer is open, so it appears without another redraw; the
    /// guide mode shows the guide on a demo photo (S07-A52, S07-A53).
    func testUnitS07A52_practicePublishesTheOpenViewerAndGuideModeShowsTheGuide() async {
        let session = PracticeSession(exitDuration: { 0 })
        XCTAssertFalse(session.isViewerOpen)
        session.start()
        await waitUntil { session.isViewerOpen }
        XCTAssertTrue(session.isViewerOpen)
        XCTAssertEqual(session.viewer.route, .viewer)
        XCTAssertEqual(
            PracticeArt.cachedScene(1, size: CGSize(width: 30, height: 20)),
            PracticeArt.cachedScene(1, size: CGSize(width: 30, height: 20)), "drawn once")

        let guide = PracticeSession(mode: .guide, exitDuration: { 0 })
        guide.start()
        await waitUntil { guide.isViewerOpen }
        guide.guide.viewerOpened()
        XCTAssertTrue(guide.guide.showsGuide, "the guide shows over the demo photo")
        XCTAssertTrue(guide.actions.inputBlocked)
        guide.guide.dismissGuide()
        XCTAssertFalse(guide.actions.inputBlocked)
    }

    /// The queue preview's button works for selected and not selected photos, also while the screen still checks;
    /// a toggled row is not reselected by a later check (S07-A56).
    func testUnitS07A56_previewToggleWorksInBothStatesAndDuringTheCheck() async {
        var fixture = ActionFixture(count: 4)
        fixture.start()
        fixture.open(0)
        await fixture.actions.perform(.queue)?.value
        await fixture.actions.perform(.queue)?.value
        await fixture.pending.present()?.value
        XCTAssertTrue(fixture.pending.selection.contains(id(0)))
        XCTAssertTrue(fixture.pending.toggleSelection(id(0)), "checked → unchecked")
        XCTAssertTrue(fixture.pending.toggleSelection(id(0)), "unchecked → checked")
        let check = fixture.pending.present()
        XCTAssertEqual(fixture.pending.phase, .checking)
        XCTAssertTrue(fixture.pending.canToggleSelection(id(1)))
        XCTAssertTrue(fixture.pending.toggleSelection(id(1)), "enabled while the screen checks")
        await check?.value
        XCTAssertFalse(fixture.pending.selection.contains(id(1)), "the check does not reselect it")
        XCTAssertTrue(fixture.pending.contains(id(1)), "still queued")
    }

    /// Queue rows near the viewport are preheated at the thumbnail size, stale rows stop, closing stops all; the
    /// cache holds 120 grid-size thumbnails (S07-A57).
    func testUnitS07A57_queueListPreheatsNearRowsAndStopsStaleOnes() {
        var fixture = ActionFixture(count: 130)
        fixture.start()
        let loader = fixture.viewerFixture.gallery.loader
        let ids = GalleryFixture.ids(120)
        for position in 0..<10 { fixture.store.listRowAppeared(position, in: ids) }
        XCTAssertTrue(loader.preheatStarted.contains(ids[15]), "rows below the viewport are preheated")
        XCTAssertFalse(loader.preheatStarted.contains(ids[60]), "bounded")
        for position in 0..<10 { fixture.store.listRowDisappeared(position) }
        for position in 100..<110 { fixture.store.listRowAppeared(position, in: ids) }
        XCTAssertTrue(loader.preheatStopped.contains(ids[15]), "stale rows stop")
        XCTAssertTrue(loader.preheatStarted.contains(ids[95]))
        fixture.store.endListPreheat()
        XCTAssertTrue(loader.preheatStopped.contains(ids[95]), "closing stops the list's preheating")
        XCTAssertGreaterThanOrEqual(GalleryStore.Limits().cacheCostLimit, 120 * 288 * 288 * 4 + 16 * 1024 * 1024)
    }

}

/// Records appearance writes. Holds "RRGGBB" strings and one Boolean only. `writes` are the background's.
@MainActor
final class FakeAppearanceStorage: AppearanceStoring {
    private var colors: [ColorRole: String] = [:]
    private(set) var writes: [String] = []
    private(set) var colorWrites: [(role: ColorRole, hex: String)] = []
    private(set) var hintText: Bool?

    init(saved: String?, colors: [ColorRole: String] = [:], hintText: Bool? = nil) {
        self.colors = colors
        self.colors[.background] = saved
        self.hintText = hintText
    }

    func loadColor(_ role: ColorRole) -> String? { colors[role] }
    func saveColor(_ hex: String, for role: ColorRole) {
        colors[role] = hex
        colorWrites.append((role, hex))
        if role == .background { writes.append(hex) }
    }
    func loadSwipeHintText() -> Bool? { hintText }
    func saveSwipeHintText(_ shown: Bool) { hintText = shown }

    /// Reset App Data (S07-A31): nothing saved any more. Not recorded as a write.
    func clearAll() {
        colors = [:]
        hintText = nil
    }
}

/// Records guide dismissal writes (S07-A14, A15). Used from main-actor tests only.
final class FakeGuideStorage: GuideStoring {
    private(set) var saved: [GuideDismissals] = []

    func loadGuideDismissals() -> GuideDismissals { saved.last ?? GuideDismissals() }
    func saveGuideDismissals(_ dismissals: GuideDismissals) { saved.append(dismissals) }
}
