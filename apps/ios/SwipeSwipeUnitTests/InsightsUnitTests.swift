import XCTest

@testable import SwipeSwipe

/// Unit cases for S05 r1: latest-N scope, largest first, review progress, Review again, external
/// changes and size estimates. Synthetic identifiers, dates and sizes only; in-memory doubles.
@MainActor
final class InsightsUnitTests: XCTestCase {
    private func id(_ index: Int) -> AssetID { GalleryFixture.id(index) }
    private let base = Date(timeIntervalSince1970: 1_796_040_000)

    private func insights(_ fixture: ActionFixture) -> InsightsStore {
        InsightsStore(
            gallery: fixture.store, viewer: fixture.viewer, actions: fixture.actions, pending: fixture.pending,
            debounce: false)
    }

    // MARK: S05-A01 Latest N

    func testUnitS05A01_latestNInputAcceptsOnlyPositiveRepresentableIntegers() {
        XCTAssertEqual(LibraryScope.parse("50"), 50)
        XCTAssertEqual(LibraryScope.parse("  7 "), 7, "surrounding spaces are ignored")
        XCTAssertEqual(LibraryScope.parse("007"), 7)
        for invalid in ["", " ", "0", "-3", "+3", "1.5", "1e3", "1,000", "abc", "٣", "99999999999999999999999"] {
            XCTAssertNil(LibraryScope.parse(invalid), "rejects \"\(invalid)\"")
        }
        XCTAssertEqual(LibraryScope.parse(String(Int.max)), Int.max, "the largest representable value")
        XCTAssertEqual(LibraryScope.latest(50).effectiveCount(available: 12), 12, "clamped to available")
        XCTAssertEqual(LibraryScope.latest(5).effectiveCount(available: 12), 5)
        XCTAssertEqual(LibraryScope.all.effectiveCount(available: 12), 12)
    }

    func testUnitS05A01_latestNTakesTheNewestBeforeDisplaySorting() {
        // Shuffled input with an undated photo and a date tie: identity, not input order, decides.
        var entries = ViewerFixture.dated(8)
        entries.append(AssetEntry(id: id(8), date: nil))
        entries.append(AssetEntry(id: id(9), date: entries[2].date))
        entries.shuffle()
        let newest = LibraryArrangement.arrange(entries, order: .newestFirst, scope: .latest(4), sizes: [:])
        XCTAssertEqual(newest.map(\.id), [id(0), id(1), id(2), id(9)], "newest four, tie broken by identifier")
        let oldest = LibraryArrangement.arrange(entries, order: .oldestFirst, scope: .latest(4), sizes: [:])
        XCTAssertEqual(oldest.map(\.id), [id(2), id(9), id(1), id(0)], "the same four, then sorted for display")
        let largest = LibraryArrangement.arrange(
            entries, order: .largestFirst, scope: .latest(2), sizes: [id(5): .known(9_000), id(1): .known(10)])
        XCTAssertEqual(largest.map(\.id), [id(1), id(0)], "scope first: the large older photo is out of scope")
        XCTAssertEqual(
            LibraryArrangement.arrange(entries, order: .newestFirst, scope: .latest(99), sizes: [:]).count, 10)
        XCTAssertEqual(LibraryArrangement.arrange(entries, order: .newestFirst, scope: .all, sizes: [:]).count, 10)
    }

    func testUnitS05A01_scopeChangesPersistKeepTheSelectionAndRejectInvalidInput() {
        var fixture = ActionFixture(count: 10)
        fixture.start()
        let insights = insights(fixture)
        fixture.viewer.open(id(2))

        insights.scopeInput = "abc"
        XCTAssertFalse(insights.applyLatest())
        XCTAssertTrue(insights.scopeInputRejected)
        XCTAssertEqual(fixture.store.scope, .all, "invalid input keeps the prior setting")
        XCTAssertTrue(fixture.viewerFixture.state.scopeWrites.isEmpty)

        insights.scopeInput = "8"
        XCTAssertTrue(insights.applyLatest())
        XCTAssertFalse(insights.scopeInputRejected)
        XCTAssertEqual(fixture.store.scope, .latest(8))
        XCTAssertEqual(fixture.viewerFixture.state.state.scope, .latest(8), "saved")
        XCTAssertEqual(fixture.viewerFixture.gallery.source.scopes.last, .latest(8))
        fixture.viewerFixture.publish(invalidated: [])
        XCTAssertEqual(fixture.store.assets.count, 8)
        XCTAssertEqual(fixture.viewer.selectedID, id(2), "the photo stays selected while it is in scope")

        insights.scopeInput = "0"
        XCTAssertFalse(insights.applyLatest())
        XCTAssertEqual(fixture.store.scope, .latest(8), "zero is rejected; the prior N stays")

        fixture.viewer.show(id(7))
        insights.scopeInput = "5"
        XCTAssertTrue(insights.applyLatest())
        fixture.viewerFixture.publish(invalidated: [])
        XCTAssertEqual(fixture.store.assets.count, 5)
        XCTAssertEqual(fixture.viewer.selectedID, id(4), "out of scope: the adjacent photo in the former order")
        XCTAssertEqual(fixture.viewer.route, .viewer)

        insights.scopeInput = " 12 "
        XCTAssertTrue(insights.applyLatest())
        fixture.viewerFixture.publish(invalidated: [])
        insights.refresh()
        XCTAssertTrue(insights.isClamped)
        XCTAssertEqual(insights.progress.inScope, 10, "clamped to the photos available")
        XCTAssertEqual(insights.progress.available, 10)

        insights.showAll()
        fixture.viewerFixture.publish(invalidated: [])
        XCTAssertEqual(fixture.store.scope, .all)
        XCTAssertEqual(fixture.store.assets.count, 10, "full scope restores every photo")
        XCTAssertEqual(fixture.viewerFixture.state.state.scope, .all)
    }

    // MARK: S05-A02 Largest first

    func testUnitS05A02_largestFirstOrdersKnownDescendingThenUnknownThenDateThenIdentifier() {
        let day: TimeInterval = 86_400
        let entries = [
            AssetEntry(id: AssetID(rawValue: "a"), date: base),
            AssetEntry(id: AssetID(rawValue: "b"), date: base.addingTimeInterval(day)),
            AssetEntry(id: AssetID(rawValue: "c"), date: base.addingTimeInterval(3 * day)),
            AssetEntry(id: AssetID(rawValue: "d"), date: base.addingTimeInterval(-day)),
            AssetEntry(id: AssetID(rawValue: "f"), date: base.addingTimeInterval(-2 * day)),
            AssetEntry(id: AssetID(rawValue: "e"), date: base.addingTimeInterval(-2 * day)),
            AssetEntry(id: AssetID(rawValue: "g"), date: nil),
            AssetEntry(id: AssetID(rawValue: "h"), date: nil),
        ]
        let sizes: [AssetID: ByteEstimate] = [
            AssetID(rawValue: "a"): .known(500), AssetID(rawValue: "b"): .known(900),
            AssetID(rawValue: "c"): .unknown, AssetID(rawValue: "e"): .known(900), AssetID(rawValue: "f"): .known(900),
            AssetID(rawValue: "g"): .known(100), AssetID(rawValue: "h"): .unknown,
        ]
        let arranged = LibraryArrangement.arrange(entries, order: .largestFirst, scope: .all, sizes: sizes)
        // Known descending; equal sizes by newest date then identifier; unknown and unread last,
        // newest known date first and undated last.
        XCTAssertEqual(arranged.map(\.id.rawValue), ["b", "e", "f", "a", "g", "c", "d", "h"])
        XCTAssertEqual(
            LibraryArrangement.arrange(entries, order: .largestFirst, scope: .all, sizes: [:]).map(\.id),
            AssetOrdering.sorted(entries, by: .newestFirst).map(\.id), "without estimates: newest first")
        XCTAssertEqual(DisplayOrder(stored: "largest"), .largestFirst)
        XCTAssertEqual(DisplayOrder(stored: "tallest"), .newestFirst)
    }

    func testUnitS05A02_arrivingEstimatesKeepTheAnchorAndOnlyInScopePhotosAreRead() {
        var fixture = ViewerFixture(entries: ViewerFixture.dated(12))
        fixture.start()
        for index in 4...6 { fixture.store.thumbnailAppeared(id(index), at: index) }
        fixture.store.setSort(.largestFirst)
        XCTAssertEqual(fixture.state.sortWrites.last, .largestFirst)
        fixture.publish(invalidated: [], rearranged: true)
        let first = fixture.store.scrollTarget
        XCTAssertEqual(first?.id, id(4), "the first visible photo stays in view")
        fixture.publish(invalidated: [], sizes: [id(9): .known(5_000), id(4): .unknown], rearranged: true)
        XCTAssertEqual(fixture.store.assets.id(at: 0), id(9), "the largest known photo moves first")
        XCTAssertEqual(fixture.store.scrollTarget?.id, id(4), "arriving estimates keep the anchor")
        XCTAssertGreaterThan(fixture.store.scrollTarget?.serial ?? 0, first?.serial ?? 0)
        XCTAssertEqual(fixture.store.size(of: id(4)), .unknown)
        XCTAssertNil(fixture.store.size(of: id(5)), "not read yet")
        XCTAssertEqual(ThumbnailCell.sizeText(.unknown), NSLocalizedString("thumbnail.size.unknown", comment: ""))
        XCTAssertNil(ThumbnailCell.sizeText(nil))

        // No whole-library scan: only in-scope photos without an estimate, in batches of 128.
        let library = (0..<300).map { AssetEntry(id: id($0), date: base.addingTimeInterval(-Double($0))) }
        let scoped = LibraryArrangement.scoped(library, scope: .latest(200))
        let missing = SizeScan.missing(in: scoped, sizes: [id(0): .known(1), id(1): .unknown, id(250): .unknown])
        XCTAssertEqual(missing.count, 198)
        XCTAssertFalse(missing.contains(id(250)))
        XCTAssertFalse(missing.contains(id(299)), "out of scope photos are never read")
        XCTAssertEqual(SizeScan.batches(missing).map(\.count), [128, 70])
    }

    // MARK: S05-A03 Progress

    func testUnitS05A03_progressSeparatesQueuedReviewedUnavailableAndUnverified() {
        let assets = StaticAssetList(ids: GalleryFixture.ids(10))
        let progress = ReviewProgress.compute(
            assets: assets, available: 12, reviewed: [id(0), id(1), id(2)], queued: [id(2), id(3)],
            residency: [id(1): .unavailable, id(4): .unavailable, id(5): .local])
        XCTAssertEqual(
            progress,
            ReviewProgress(
                inScope: 10, available: 12, reviewed: 2, queued: 2, unavailable: 1, remaining: 5, unverified: 4))
    }

    func testUnitS05A03_viewerResidencyFeedsProgressAndHistoricalTotalsIgnoreTheScope() async {
        var fixture = ActionFixture(count: 8)
        fixture.start()
        let insights = insights(fixture)
        fixture.open(1)
        fixture.viewerFixture.deliverViewer(id(1), .image(GalleryFixture.image(), degraded: false))
        fixture.viewer.show(id(2))
        fixture.viewerFixture.deliverViewer(id(2), .unavailable)
        insights.refresh()
        XCTAssertEqual(insights.progress.unavailable, 1)
        XCTAssertEqual(insights.progress.remaining, 7)
        XCTAssertEqual(insights.progress.unverified, 6, "a thumbnail is not proof; only the viewer's local image is")

        try? fixture.queue.addPending(id(6), previousReview: false, at: base)
        try? fixture.queue.addPending(id(7), previousReview: false, at: base)
        fixture.pending.reload()
        fixture.deletion.estimates = [id(6): 1_000_000]
        await fixture.pending.present()?.value
        await fixture.pending.deleteSelected()?.value
        let totals = DeletionTotals(deletedCount: 2, knownBytes: 1_000_000, knownSizeCount: 1)
        XCTAssertEqual(insights.totals, totals)

        fixture.store.setScope(.latest(2))
        fixture.viewerFixture.publish(invalidated: [])
        insights.refresh()
        XCTAssertEqual(insights.progress.inScope, 2)
        XCTAssertEqual(insights.totals, totals, "historical totals do not depend on the scope")
        fixture.store.setSort(.largestFirst)
        fixture.viewerFixture.publish(invalidated: [], rearranged: true)
        XCTAssertEqual(insights.totals, totals, "nor on the order")
    }

    // MARK: S05-A04 Review again

    func testUnitS05A04_reviewAgainVisitsEachReviewedPhotoOnceWithoutCountingDeletions() {
        var fixture = ActionFixture(count: 6, reviewed: [1, 3, 4])
        fixture.start()
        try? fixture.queue.addPending(id(4), previousReview: true, at: base)
        fixture.pending.reload()
        let insights = insights(fixture)
        XCTAssertTrue(insights.canReviewAgain)
        insights.isPresented = true
        insights.reviewAgain()
        XCTAssertFalse(insights.isPresented)
        XCTAssertEqual(fixture.viewer.route, .viewer)
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "the first reviewed photo in the displayed order")
        XCTAssertEqual(fixture.actions.reviewAgain?.order, [id(1), id(3)], "queued photos stay in the queue")
        XCTAssertEqual(fixture.actions.reviewAgainRemaining, 2)

        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "a reviewed photo is visited, not passed over")
        XCTAssertEqual(fixture.actions.reviewAgainRemaining, 1)
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.route, .grid, "each photo once: the pass ends")
        XCTAssertEqual(fixture.actions.notice, .reviewAgainFinished)
        XCTAssertNil(fixture.actions.reviewAgain)
        XCTAssertEqual(fixture.pending.deletedCount, 0, "historical delete totals unchanged")
        XCTAssertEqual(fixture.deletion.requests, 0)
        XCTAssertTrue(fixture.actions.isReviewed(id(1)) && fixture.actions.isReviewed(id(3)))

        let empty = ActionFixture(count: 3)
        empty.viewerFixture.store.start()
        empty.actions.startReviewAgain()
        XCTAssertEqual(empty.actions.notice, .nothingToReviewAgain)
        XCTAssertEqual(empty.viewer.route, .grid)
    }

    func testUnitS05A04_newArrivalsStayForNormalBrowsingAndClosingEndsThePass() {
        var fixture = ActionFixture(count: 4, reviewed: [0, 1, 2])
        fixture.start()
        fixture.actions.startReviewAgain()
        XCTAssertEqual(fixture.viewer.selectedID, id(0))

        let arrival = AssetEntry(id: AssetID(rawValue: "synthetic-new"), date: base.addingTimeInterval(86_400))
        fixture.viewerFixture.replaceEntries([arrival] + fixture.viewerFixture.entries, invalidated: [])
        XCTAssertEqual(fixture.actions.reviewAgain?.contains(arrival.id), false, "frozen on entry")
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "the new photo is not part of the pass")

        fixture.viewer.close()
        XCTAssertNil(fixture.actions.reviewAgain, "leaving the viewer discards the pass")
        fixture.viewer.open(arrival.id)
        fixture.actions.perform(.skip)
        XCTAssertEqual(fixture.viewer.selectedID, id(3), "normal browsing: the next unreviewed photo")
        XCTAssertTrue(fixture.actions.isReviewed(arrival.id), "the arrival was reviewable in normal browsing")
    }

    // MARK: S05-A05 External changes

    func testUnitS05A05_externalChangesInvalidateFactsAndUndoKeepPendingAndCountNothing() async {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        // A saved "previous" is honored (S07-A02), so the viewer lands on the photo edited below.
        fixture.actions.setAdvanceDirection(.previous)
        fixture.open(2)
        await fixture.actions.perform(.queue)?.value
        XCTAssertEqual(fixture.actions.undoRecord?.assetID, id(2))
        XCTAssertEqual(fixture.viewer.selectedID, id(1))
        fixture.viewerFixture.deliverViewer(id(1), .image(GalleryFixture.image(), degraded: false))
        XCTAssertEqual(fixture.viewer.residency[id(1)], .local)

        // Photos deletes the queued photo elsewhere and edits the shown one.
        let remaining = fixture.viewerFixture.entries.filter { $0.id != id(2) }
        fixture.viewerFixture.replaceEntries(remaining, invalidated: [id(2), id(1)])
        XCTAssertNil(fixture.actions.undoRecord, "the Undo of a removed photo is dropped")
        XCTAssertNil(fixture.viewer.residency[id(1)], "an edited photo must be verified again")
        XCTAssertEqual(fixture.viewer.selectedID, id(1), "the selection is preserved")
        XCTAssertTrue(fixture.pending.contains(id(2)), "the unresolved pending row stays")
        fixture.deletion.checks[id(2)] = .missing
        await fixture.pending.present()?.value
        XCTAssertFalse(fixture.pending.isAccessible(id(2)), "its media is not shown")
        XCTAssertTrue(fixture.pending.isAccessible(id(0)) == false, "never checked: not shown either")
        XCTAssertEqual(fixture.pending.deletedCount, 0, "an external deletion is never counted")
        XCTAssertEqual(fixture.pending.totals, DeletionTotals())

        // An edit (our own favorite change arrives as one) keeps a favorite Undo: it is checked on use.
        fixture.pending.isPresented = false
        fixture.open(4)
        await fixture.actions.perform(.favorite)?.value
        XCTAssertEqual(fixture.actions.undoRecord?.assetID, id(4))
        fixture.viewerFixture.publish(invalidated: [id(4)])
        XCTAssertEqual(fixture.actions.undoRecord?.assetID, id(4))
        fixture.viewerFixture.publish(invalidated: nil)
        XCTAssertTrue(fixture.viewer.residency.isEmpty, "a non-incremental change resets every fact")

        var sizes: [AssetID: ByteEstimate] = [id(1): .known(10), id(2): .unknown, id(3): .known(30)]
        SizeScan.invalidate(&sizes, [id(1), id(2)])
        XCTAssertEqual(sizes, [id(3): .known(30)], "affected estimates are read again")
        SizeScan.invalidate(&sizes, nil)
        XCTAssertTrue(sizes.isEmpty)
    }

    // MARK: S05-A06 Estimates of a confirmed batch

    func testUnitS05A06_commitJournalsSnapshottedEstimatesAndLabelsUnknownSizes() async throws {
        var fixture = ActionFixture(count: 6)
        fixture.start()
        for index in [1, 2, 3] {
            try fixture.queue.addPending(id(index), previousReview: false, at: base.addingTimeInterval(Double(index)))
        }
        fixture.pending.reload()
        fixture.deletion.estimates = [id(1): 2_000_000, id(2): 500_000]
        fixture.deletion.result = .cancelled
        await fixture.pending.present()?.value
        await fixture.pending.deleteSelected()?.value
        XCTAssertEqual(fixture.pending.totals, DeletionTotals(), "a cancelled deletion adds nothing")
        XCTAssertEqual(fixture.queue.records.last?.estimates, [id(1): 2_000_000, id(2): 500_000], "journaled first")

        fixture.deletion.result = nil
        await fixture.pending.retry()?.value
        XCTAssertEqual(
            fixture.pending.totals, DeletionTotals(deletedCount: 3, knownBytes: 2_500_000, knownSizeCount: 2))
        XCTAssertEqual(fixture.pending.totals.unknownSizeCount, 1, "shown as a separate unknown count")
        XCTAssertTrue(ByteText.text(2_500_000).contains("MB"))
        XCTAssertEqual(
            NSLocalizedString("progress.estimate.value", comment: ""), "About %@", "labelled as an estimate")
        XCTAssertFalse(
            NSLocalizedString("progress.footer.deleted", comment: "").lowercased().contains("freed up"),
            "never claims freed space")
    }

    func testUnitS05_everyNewTextResolves() {
        let keys = [
            "sort.largest", "gallery.sizesPending", "thumbnail.size.unknown", "progress.button", "progress.title",
            "progress.done", "progress.scope", "progress.scope.all", "progress.scope.latest",
            "progress.scope.placeholder", "progress.scope.apply", "progress.scope.invalid", "progress.scope.showing",
            "progress.scope.clamped", "progress.section.progress", "progress.remaining", "progress.unverified",
            "progress.reviewed", "progress.queued", "progress.unavailable", "progress.reviewAgain",
            "progress.footer.progress", "progress.section.deleted", "progress.deleted", "progress.estimate",
            "progress.estimate.none", "progress.estimate.value", "progress.unknownSizes", "progress.footer.deleted",
            "review.again.finished", "review.again.nothing", "review.again.remaining",
        ]
        for key in keys {
            XCTAssertNotEqual(L10n.string(key), key, "unresolved key \(key)")
        }
        for notice in [ActionStore.Notice.reviewAgainFinished, .nothingToReviewAgain, .allReviewed, .endReached] {
            let key = ReviewNoticeBanner.key(notice)
            XCTAssertNotEqual(L10n.string(key), key)
        }
        XCTAssertEqual(DisplayOrder.largestFirst.titleKey, "sort.largest")
    }

    // MARK: Performance gate (S05): 50k and 100k metadata snapshots

    func testPerfS05_arrange50kMetadataLargestFirst() {
        let (entries, sizes) = Self.metadata(count: 50_000)
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            _ = LibraryArrangement.arrange(entries, order: .largestFirst, scope: .all, sizes: sizes)
        }
    }

    func testPerfS05_arrange100kMetadataLargestFirstAndLatestN() {
        let (entries, sizes) = Self.metadata(count: 100_000)
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            _ = LibraryArrangement.arrange(entries, order: .largestFirst, scope: .all, sizes: sizes)
            _ = LibraryArrangement.arrange(entries, order: .oldestFirst, scope: .latest(50_000), sizes: [:])
        }
    }

    /// Synthetic metadata: descending dates with ties, every 7th size unknown, every 11th unread.
    private static func metadata(count: Int) -> ([AssetEntry], [AssetID: ByteEstimate]) {
        let base = Date(timeIntervalSince1970: 1_796_040_000)
        var entries: [AssetEntry] = []
        var sizes: [AssetID: ByteEstimate] = [:]
        entries.reserveCapacity(count)
        for index in 0..<count {
            let id = GalleryFixture.id(index)
            entries.append(AssetEntry(id: id, date: index % 25 == 24 ? nil : base.addingTimeInterval(-Double(index / 2))))
            if index % 11 == 10 { continue }
            sizes[id] = index % 7 == 6 ? .unknown : .known(Int64(500_000 + (index * 7919) % 4_000_000))
        }
        return (entries.shuffled(), sizes)
    }
}
