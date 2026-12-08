import CoreData
import XCTest

@testable import SwipeSwipe

/// Unit cases for the S02 local store (Preferences and Resume). Each case uses its own temporary
/// directory; nothing touches the app's real store.
final class LocalStoreUnitTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalStoreUnitTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL { directory.appendingPathComponent(CoreDataLocalStore.fileName) }

    // Unit-S02-A03: a fresh store is newest first; sort and resume survive a reopen.
    func testUnitS02A03_freshStoreIsNewestFirstAndValuesRoundTrip() {
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readState(), LocalState(sort: .newestFirst, resumeID: nil))

        store.saveSort(.oldestFirst)
        store.saveResume(AssetID(rawValue: "synthetic-7"))
        store.flushWrites()

        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(
            reopened.readState(), LocalState(sort: .oldestFirst, resumeID: AssetID(rawValue: "synthetic-7")))
        reopened.saveResume(nil)
        reopened.flushWrites()
        XCTAssertNil(CoreDataLocalStore(directory: directory).readState().resumeID)
    }

    // Unit-S02-A03: an upgraded store without Preferences, or with a value this version does not know,
    // yields newest first. (S01 had no store: its upgrade is the fresh case.)
    func testUnitS02A03_migratedOrUnknownPreferencesYieldNewestFirst() throws {
        _ = CoreDataLocalStore(directory: directory)
        try writeDirectly { context in
            let resume = NSEntityDescription.insertNewObject(forEntityName: "Resume", into: context)
            resume.setValue("synthetic-1", forKey: "assetID")
        }
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readState().sort, .newestFirst)

        try writeDirectly { context in
            let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context)
            preferences.setValue("largest", forKey: "sort")
        }
        let state = CoreDataLocalStore(directory: directory).readState()
        XCTAssertEqual(state.sort, .newestFirst)
        XCTAssertEqual(state.resumeID, AssetID(rawValue: "synthetic-1"))
    }

    // Unit-S02-A04: the whole store directory, SQLite sidecars included, is excluded from backup,
    // at creation and again after reopening.
    func testUnitS02A04_storeDirectoryIsExcludedFromBackup() throws {
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertTrue(CoreDataLocalStore.isExcludedFromBackup(directory))
        store.saveSort(.oldestFirst)
        store.flushWrites()

        var url = directory!
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        try url.setResourceValues(values)
        _ = CoreDataLocalStore(directory: directory)
        XCTAssertTrue(CoreDataLocalStore.isExcludedFromBackup(directory), "rechecked on every open")
    }

    // Unit-S02-A04 / S03 / S04 storage: identifiers, dates, flags, counts and settings only; no photo binaries
    // or other metadata.
    func testUnitS02A04_modelHoldsNoImageData() {
        let model = CoreDataLocalStore.model
        XCTAssertEqual(
            Set(model.entities.compactMap(\.name)),
            ["Preferences", "Resume", "Review", "Operation", "Item", "Pending", "Totals"])
        let attributes = model.entities.flatMap { $0.attributesByName.values }
        XCTAssertEqual(
            Set(attributes.map(\.name)),
            ["sort", "assetID", "reviewedAt", "uuid", "kind", "status", "createdAt", "operationID", "priorFavorite",
             "intendedFavorite", "reviewDirection", "previousReview", "addedAt", "interrupted", "deletedCount",
             "scopeN", "byteEstimate", "knownBytes", "knownSizeCount", "background"])
        let allowed: Set<NSAttributeType> = [
            .stringAttributeType, .dateAttributeType, .UUIDAttributeType, .booleanAttributeType, .integer64AttributeType,
        ]
        XCTAssertTrue(attributes.allSatisfy { allowed.contains($0.attributeType) }, "no binary or transformable data")
        XCTAssertEqual(model.versionIdentifiers, [CoreDataLocalStore.modelVersion])
        let version1 = CoreDataLocalStore.modelVersion1
        XCTAssertEqual(Set(version1.entities.compactMap(\.name)), ["Preferences", "Resume"], "version 1 is kept as shipped")
        let version3 = CoreDataLocalStore.modelVersion3
        XCTAssertNil(
            version3.entitiesByName["Totals"]?.attributesByName["knownBytes"], "version 3 is kept as built, without S05 fields")
        XCTAssertNil(
            CoreDataLocalStore.modelVersion4.entitiesByName["Preferences"]?.attributesByName["background"],
            "version 4 is kept as built, without the S07 background")
        XCTAssertNil(
            CoreDataLocalStore.modelVersion5.entitiesByName["Preferences"]?.attributesByName["guideDismissed"],
            "version 5 is kept as built, without the S07 r5 guide fields")
    }

    // Unit-S03-A01: a review is saved before the call returns, once per photo, and survives a reopen.
    func testUnitS03A01_reviewIsSavedOncePerPhotoAndSurvivesReopen() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        try store.setReviewed(AssetID(rawValue: "synthetic-1"), at: date)
        try store.setReviewed(AssetID(rawValue: "synthetic-1"), at: date)
        try store.setReviewed(AssetID(rawValue: "synthetic-2"), at: date)
        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(reopened.reviewedIDs(), [AssetID(rawValue: "synthetic-1"), AssetID(rawValue: "synthetic-2")])
        XCTAssertEqual(try rowCount("Review"), 2, "existence means reviewed; one row per photo")
    }

    // Unit-S03-A02 / A03: the intent is journaled before Photos; the outcome and review change save together;
    // reopening compacts finished entries and marks an unanswered one interrupted.
    func testUnitS03A02_journalRecordsIntentOutcomeAndCompactsOnReopen() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        let photo = AssetID(rawValue: "synthetic-3")
        let done = FavoriteIntent(
            operationID: UUID(), kind: .favorite, assetID: photo, priorFavorite: false, intendedFavorite: true)
        try store.recordIntent(done, at: date)
        XCTAssertEqual(store.journal().map(\.status), ["pending"])
        try store.finishIntent(done.operationID, outcome: .succeeded, review: .mark(photo), at: date)
        XCTAssertEqual(store.reviewedIDs(), [photo])

        let undo = FavoriteIntent(
            operationID: UUID(), kind: .undoFavorite, assetID: photo, priorFavorite: true, intendedFavorite: false)
        try store.recordIntent(undo, at: date)
        try store.finishIntent(undo.operationID, outcome: .succeeded, review: .clear(photo), at: date)
        XCTAssertTrue(store.reviewedIDs().isEmpty, "undo clears the review in the same save")

        let unanswered = FavoriteIntent(
            operationID: UUID(), kind: .favorite, assetID: AssetID(rawValue: "synthetic-4"), priorFavorite: false,
            intendedFavorite: true)
        try store.recordIntent(unanswered, at: date)
        XCTAssertThrowsError(
            try store.finishIntent(UUID(), outcome: .succeeded, review: .mark(photo), at: date), "unknown operation")
        XCTAssertTrue(store.reviewedIDs().isEmpty, "a failed finish saves nothing")

        let reopened = CoreDataLocalStore(directory: directory)
        let journal = reopened.journal()
        XCTAssertEqual(journal.count, 1, "finished entries are compacted")
        XCTAssertEqual(journal.first?.status, CoreDataLocalStore.interruptedStatus)
        XCTAssertEqual(journal.first?.assetID, "synthetic-4")
        XCTAssertEqual(try rowCount("Item"), 1)
        XCTAssertTrue(CoreDataLocalStore(directory: directory).journal().isEmpty, "the tombstone goes on the next open")
    }

    // Unit-S03 migration: a version 1 store (S02) migrates on a copy, keeps sort and resume, and stays excluded.
    func testUnitS03_version1StoreMigratesKeepingPreferencesAndResume() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion1) { context in
            NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context).setValue("oldest", forKey: "sort")
            NSEntityDescription.insertNewObject(forEntityName: "Resume", into: context)
                .setValue("synthetic-9", forKey: "assetID")
        }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: storeURL, options: nil)
        XCTAssertFalse(CoreDataLocalStore.model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))

        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readState(), LocalState(sort: .oldestFirst, resumeID: AssetID(rawValue: "synthetic-9")))
        XCTAssertTrue(store.reviewedIDs().isEmpty)
        try store.setReviewed(AssetID(rawValue: "synthetic-9"), at: Date())
        XCTAssertTrue(CoreDataLocalStore.isExcludedFromBackup(directory))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent(CoreDataLocalStore.migrationDirectoryName).path),
            "the working copy is removed")
        let migrated = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: storeURL, options: nil)
        XCTAssertTrue(CoreDataLocalStore.model.isConfiguration(withName: nil, compatibleWithStoreMetadata: migrated))
    }

    // Unit-S03 migration: a failed verification leaves the version 1 store byte for byte and removes the copy.
    func testUnitS03_failedMigrationVerificationKeepsTheOriginalStore() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion1) { context in
            NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context).setValue("oldest", forKey: "sort")
        }
        let before = try Data(contentsOf: storeURL)
        var compared: (before: [String], after: [String])?

        let migrated = CoreDataLocalStore.migrate(at: storeURL, in: directory, from: CoreDataLocalStore.modelVersion1) {
            old, new in
            compared = (old, new)
            return false
        }
        XCTAssertFalse(migrated)
        XCTAssertEqual(compared?.before, compared?.after, "the forced failure is the only difference")
        XCTAssertFalse(compared?.before.isEmpty ?? true, "rows were read")
        XCTAssertEqual(try Data(contentsOf: storeURL), before, "the original store is untouched")
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: directory.appendingPathComponent(CoreDataLocalStore.migrationDirectoryName).path),
            "the working copy is removed")
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: storeURL, options: nil)
        XCTAssertTrue(
            CoreDataLocalStore.modelVersion1.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata),
            "still a version 1 store, so the next launch tries again")
    }

    // Unit-S03 storage (owner decision 2026-12-03): a failed migration is reported as recoverable, keeps
    // the original store and its data, and Try Again opens it without a relaunch.
    @MainActor
    func testUnitS03_failedMigrationIsRecoverableAndTryAgainKeepsTheData() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion1) { context in
            NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context).setValue("oldest", forKey: "sort")
            NSEntityDescription.insertNewObject(forEntityName: "Resume", into: context)
                .setValue("synthetic-4", forKey: "assetID")
        }
        let before = try Data(contentsOf: storeURL)

        let store = CoreDataLocalStore(directory: directory) { _, _ in false }
        XCTAssertEqual(store.status, .migrationFailed)
        XCTAssertEqual(store.condition, .migrationFailed)
        XCTAssertEqual(store.readState(), LocalState(), "runs on defaults meanwhile")
        XCTAssertThrowsError(try store.setReviewed(AssetID(rawValue: "synthetic-1"), at: Date()), "saves nothing")
        XCTAssertEqual(try Data(contentsOf: storeURL), before, "the original store is preserved")
        XCTAssertEqual(store.retryOpen(), .migrationFailed, "still failing: still preserved")
        XCTAssertEqual(try Data(contentsOf: storeURL), before)

        store.verifyMigration = { $0 == $1 }
        XCTAssertEqual(store.retryOpen(), .ready)
        XCTAssertEqual(store.readState(), LocalState(sort: .oldestFirst, resumeID: AssetID(rawValue: "synthetic-4")))
        try store.setReviewed(AssetID(rawValue: "synthetic-1"), at: Date())
        XCTAssertEqual(store.retryOpen(), .ready, "retrying an open store changes nothing")
        XCTAssertEqual(store.reviewedIDs(), [AssetID(rawValue: "synthetic-1")])
    }

    // Unit-S04 storage: a version 2 (S03) store migrates to version 3 keeping reviews and preferences.
    func testUnitS04_version2StoreMigratesKeepingReviewStates() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion2) { context in
            NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context).setValue("oldest", forKey: "sort")
            for number in [3, 8] {
                let review = NSEntityDescription.insertNewObject(forEntityName: "Review", into: context)
                review.setValue("synthetic-\(number)", forKey: "assetID")
                review.setValue(Date(timeIntervalSince1970: 1_796_040_000), forKey: "reviewedAt")
            }
        }
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.reviewedIDs(), [AssetID(rawValue: "synthetic-3"), AssetID(rawValue: "synthetic-8")])
        XCTAssertEqual(store.readState().sort, .oldestFirst)
        XCTAssertTrue(store.pendingEntries().isEmpty)
        XCTAssertEqual(store.deletedTotal(), 0)
        XCTAssertEqual(store.advanceDirection(), .next, "unset means the default, next since S07-A02")
        XCTAssertTrue(CoreDataLocalStore.isExcludedFromBackup(directory))
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: storeURL, options: nil)
        XCTAssertTrue(CoreDataLocalStore.model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))
    }

    // Unit-S05 storage: a version 3 store migrates on a copy; queue, reviews, settings and the deleted
    // count are kept, and deletions recorded before S05 stay of unknown size.
    func testUnitS05_version3StoreMigratesKeepingHistoricalSizesUnknown() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion3) { context in
            let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context)
            preferences.setValue("oldest", forKey: "sort")
            preferences.setValue("next", forKey: "reviewDirection")
            let review = NSEntityDescription.insertNewObject(forEntityName: "Review", into: context)
            review.setValue("synthetic-4", forKey: "assetID")
            let pending = NSEntityDescription.insertNewObject(forEntityName: "Pending", into: context)
            pending.setValue("synthetic-4", forKey: "assetID")
            pending.setValue(Date(timeIntervalSince1970: 1_796_040_000), forKey: "addedAt")
            NSEntityDescription.insertNewObject(forEntityName: "Totals", into: context)
                .setValue(Int64(4), forKey: "deletedCount")
        }
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readState().sort, .oldestFirst)
        XCTAssertEqual(store.readState().scope, .all, "no scope before S05 means all photos")
        XCTAssertEqual(store.advanceDirection(), .next)
        XCTAssertEqual(store.pendingEntries().map(\.assetID), [AssetID(rawValue: "synthetic-4")])
        XCTAssertEqual(store.reviewedIDs(), [AssetID(rawValue: "synthetic-4")])
        XCTAssertEqual(store.deletionTotals(), DeletionTotals(deletedCount: 4, knownBytes: 0, knownSizeCount: 0))
        XCTAssertEqual(store.deletionTotals().unknownSizeCount, 4, "historical unknown bytes remain unknown")
        XCTAssertTrue(CoreDataLocalStore.isExcludedFromBackup(directory))
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: storeURL, options: nil)
        XCTAssertTrue(CoreDataLocalStore.model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))
    }

    // Unit-S05-A01: Latest N survives a reopen; all photos clears it; unusable stored values mean all photos.
    func testUnitS05A01_scopeSurvivesReopenAndUnusableValuesMeanAll() throws {
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.readState().scope, .all)
        store.saveScope(.latest(50))
        store.flushWrites()
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readState().scope, .latest(50))
        store.saveScope(.all)
        store.flushWrites()
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readState().scope, .all)

        XCTAssertEqual(LibraryScope(storedN: 0), .all)
        XCTAssertEqual(LibraryScope(storedN: -3), .all)
        XCTAssertEqual(LibraryScope(storedN: nil), .all)
        XCTAssertEqual(LibraryScope(storedN: 7), .latest(7))
        XCTAssertEqual(LibraryScope.latest(7).storedN, 7)
        XCTAssertNil(LibraryScope.all.storedN)
    }

    // Unit-S05-A06: a confirmed batch adds only the known estimates snapshotted in its journal, once;
    // photos without one are counted as unknown size, and unconfirmed photos add nothing.
    func testUnitS05A06_confirmedBatchSumsOnlyKnownSnapshottedEstimates() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        let ids = (1...3).map { AssetID(rawValue: "synthetic-\($0)") }
        for (offset, id) in ids.enumerated() {
            try store.addPending(id, previousReview: false, at: date.addingTimeInterval(Double(offset)))
        }
        let operation = UUID()
        // synthetic-1 known, synthetic-2 known but not confirmed by Photos, synthetic-3 unknown.
        try store.recordDeletion(operation, ids: ids, estimates: [ids[0]: 1_500_000, ids[1]: 900_000], at: date)
        XCTAssertEqual(try store.finishDeletion(operation, outcome: .deleted([ids[0], ids[2]]), at: date), 2)
        let expected = DeletionTotals(deletedCount: 2, knownBytes: 1_500_000, knownSizeCount: 1)
        XCTAssertEqual(store.deletionTotals(), expected)
        XCTAssertEqual(store.deletionTotals().unknownSizeCount, 1)
        XCTAssertEqual(try store.finishDeletion(operation, outcome: .deleted(Set(ids)), at: date), 0, "credited once")
        XCTAssertEqual(store.deletionTotals(), expected)
        XCTAssertEqual(CoreDataLocalStore(directory: directory).deletionTotals(), expected, "survives a reopen")
        XCTAssertEqual(store.pendingEntries().map(\.assetID), [ids[1]], "the unconfirmed photo stays queued")
    }

    // Unit-S04-A01 / A02: the queue survives a reopen; leaving it restores the earlier review state.
    func testUnitS04A01_pendingRowsSurviveReopenAndRestoreReviews() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        let first = AssetID(rawValue: "synthetic-1")
        let second = AssetID(rawValue: "synthetic-2")
        try store.setReviewed(second, at: date)
        try store.addPending(first, previousReview: false, at: date)
        try store.addPending(second, previousReview: true, at: date.addingTimeInterval(1))
        try store.addPending(first, previousReview: true, at: date)
        try store.saveAdvanceDirection(.next)

        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(reopened.pendingEntries().map(\.assetID), [first, second], "kept in queue order, once each")
        XCTAssertEqual(reopened.pendingEntries().map(\.previousReview), [false, true])
        XCTAssertEqual(reopened.reviewedIDs(), [first, second], "queueing marks reviewed in the same save")
        XCTAssertEqual(reopened.advanceDirection(), .next)

        XCTAssertEqual(try reopened.removePending(first), false)
        XCTAssertEqual(try reopened.removePending(second), true)
        XCTAssertNil(try reopened.removePending(AssetID(rawValue: "synthetic-9")))
        XCTAssertEqual(reopened.reviewedIDs(), [second], "each photo is back to its earlier review state")
        XCTAssertTrue(CoreDataLocalStore(directory: directory).pendingEntries().isEmpty)
    }

    // Unit-S04-A03 to A05: the journal locks rows; release credits nothing; success is credited once,
    // only for journaled IDs Photos confirmed.
    func testUnitS04A05_deletionJournalCreditsConfirmedIDsOnce() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        let ids = (1...3).map { AssetID(rawValue: "synthetic-\($0)") }
        for (offset, id) in ids.enumerated() {
            try store.addPending(id, previousReview: false, at: date.addingTimeInterval(Double(offset)))
        }
        let cancelled = UUID()
        try store.recordDeletion(cancelled, ids: [ids[0], ids[1]], at: date)
        XCTAssertEqual(store.pendingEntries().map(\.operationID), [cancelled, cancelled, nil])
        XCTAssertThrowsError(try store.removePending(ids[0]), "a row Photos is answering for stays")
        XCTAssertThrowsError(try store.recordDeletion(UUID(), ids: [ids[0]], at: date), "no double submission")
        XCTAssertEqual(try store.finishDeletion(cancelled, outcome: .released, at: date), 0)
        XCTAssertEqual(store.pendingEntries().count, 3, "cancel keeps every row")
        XCTAssertEqual(store.deletedTotal(), 0, "cancel counts zero deletions")

        let confirmed = UUID()
        try store.recordDeletion(confirmed, ids: [ids[0], ids[1]], at: date)
        let outcome = DeletionOutcome.deleted([ids[0], AssetID(rawValue: "synthetic-9")])
        XCTAssertEqual(try store.finishDeletion(confirmed, outcome: outcome, at: date), 1, "only journaled and confirmed")
        XCTAssertEqual(try store.finishDeletion(confirmed, outcome: outcome, at: date), 0, "a repeated success")
        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(reopened.deletedTotal(), 1, "credited once")
        XCTAssertEqual(reopened.pendingEntries().map(\.assetID), [ids[1], ids[2]])
        XCTAssertEqual(reopened.pendingEntries().map(\.operationID), [nil, nil], "the unconfirmed row is released")
        XCTAssertEqual(reopened.reviewedIDs(), [ids[1], ids[2]], "the deleted photo's review is gone with it")
    }

    // Unit-S04-A05: a process that dies mid-commit leaves the result unknown: rows return to the queue
    // marked interrupted, nothing is credited, and a late answer credits nothing.
    func testUnitS04A05_interruptedDeletionStaysUnknown() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        let ids = [AssetID(rawValue: "synthetic-1"), AssetID(rawValue: "synthetic-2")]
        try store.addPending(ids[0], previousReview: false, at: date)
        try store.addPending(ids[1], previousReview: false, at: date.addingTimeInterval(1))
        let operation = UUID()
        try store.recordDeletion(operation, ids: ids, at: date)

        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(reopened.pendingEntries().map(\.interrupted), [true, true])
        XCTAssertEqual(reopened.pendingEntries().map(\.operationID), [nil, nil], "released, never replayed")
        XCTAssertEqual(reopened.deletedTotal(), 0)
        XCTAssertEqual(reopened.journal().map(\.status), [CoreDataLocalStore.interruptedStatus])
        XCTAssertEqual(
            try reopened.finishDeletion(operation, outcome: .deleted(Set(ids)), at: date), 0, "no late credit")
        XCTAssertEqual(reopened.deletedTotal(), 0)
        XCTAssertEqual(try reopened.removePending(ids[0]), false, "an interrupted row can be removed")
    }

    // Unit-S07-A12: the cold-start clear removes abandoned rows in one save, restoring each review state
    // from before queueing; interrupted rows, other reviews, totals and settings stay.
    func testUnitS07A12_coldStartClearKeepsInterruptedRowsAndRestoresReviews() throws {
        let store = CoreDataLocalStore(directory: directory)
        let date = Date(timeIntervalSince1970: 1_796_040_000)
        let fresh = AssetID(rawValue: "synthetic-1")
        let reviewedBefore = AssetID(rawValue: "synthetic-2")
        let interrupted = AssetID(rawValue: "synthetic-3")
        let skipped = AssetID(rawValue: "synthetic-4")
        try store.setReviewed(reviewedBefore, at: date)
        try store.setReviewed(skipped, at: date)
        try store.addPending(fresh, previousReview: false, at: date)
        try store.addPending(reviewedBefore, previousReview: true, at: date)
        try store.addPending(interrupted, previousReview: false, at: date)
        try store.recordDeletion(UUID(), ids: [interrupted], at: date)
        store.saveBackgroundHex("1A2B3C")
        store.flushWrites()

        // A new process: the open compacts the journal, then the composition clears the queue.
        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(try reopened.clearAbandonedPending(), 2)
        XCTAssertEqual(reopened.pendingEntries().map(\.assetID), [interrupted], "the interrupted row stays")
        XCTAssertEqual(reopened.pendingEntries().first?.interrupted, true)
        XCTAssertEqual(reopened.reviewedIDs(), [reviewedBefore, skipped, interrupted])
        XCTAssertEqual(reopened.deletedTotal(), 0, "nothing is counted")
        XCTAssertEqual(reopened.readBackground(), "1A2B3C", "appearance is kept")
        XCTAssertEqual(try reopened.clearAbandonedPending(), 0, "a second clear finds nothing")
    }

    // Unit-S03 migration: a store of an unknown schema is neither migrated nor reset.
    func testUnitS03_unknownSchemaIsKeptUntouched() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let entity = NSEntityDescription()
        entity.name = "Future"
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        let field = NSAttributeDescription()
        field.name = "value"
        field.attributeType = .stringAttributeType
        entity.properties = [field]
        let future = NSManagedObjectModel()
        future.entities = [entity]
        try writeDirectly(model: future) { context in
            NSEntityDescription.insertNewObject(forEntityName: "Future", into: context).setValue("x", forKey: "value")
        }
        let before = try Data(contentsOf: storeURL)

        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .unavailable)
        XCTAssertEqual(store.readState(), LocalState())
        XCTAssertThrowsError(try store.setReviewed(AssetID(rawValue: "synthetic-1"), at: Date()))
        XCTAssertEqual(try Data(contentsOf: storeURL), before, "the file is left untouched")
    }

    private func rowCount(_ entity: String) throws -> Int {
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: CoreDataLocalStore.model)
        let store = try coordinator.addPersistentStore(
            ofType: NSSQLiteStoreType, configurationName: nil, at: storeURL,
            options: [NSReadOnlyPersistentStoreOption: true])
        defer { try? coordinator.remove(store) }
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return try context.performAndWait { try context.count(for: NSFetchRequest<NSManagedObject>(entityName: entity)) }
    }

    // Unit-S02-A04: a store that cannot be opened is never reset; the app runs on defaults.
    func testUnitS02A04_unreadableStoreIsKeptAndDefaultsApply() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let garbage = Data("not a database".utf8)
        try garbage.write(to: storeURL)

        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .unavailable)
        XCTAssertEqual(store.readState(), LocalState())
        store.saveSort(.oldestFirst)
        store.flushWrites()
        XCTAssertEqual(try Data(contentsOf: storeURL), garbage, "the file is left untouched")
    }

    // Unit-S07 storage: a version 4 store migrates on a copy keeping every setting, including a saved
    // "previous", which is honored; no background means the default.
    func testUnitS07_version4StoreMigratesKeepingSettingsAndSavedPrevious() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion4) { context in
            let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context)
            preferences.setValue("largest", forKey: "sort")
            preferences.setValue("previous", forKey: "reviewDirection")
            preferences.setValue(Int64(25), forKey: "scopeN")
            let review = NSEntityDescription.insertNewObject(forEntityName: "Review", into: context)
            review.setValue("synthetic-7", forKey: "assetID")
        }
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readState().sort, .largestFirst)
        XCTAssertEqual(store.readState().scope, .latest(25))
        XCTAssertEqual(store.advanceDirection(), .previous, "an explicitly saved previous is honored")
        XCTAssertEqual(store.reviewedIDs(), [AssetID(rawValue: "synthetic-7")])
        XCTAssertNil(store.readBackground(), "no background chosen yet")
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: storeURL, options: nil)
        XCTAssertTrue(CoreDataLocalStore.model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))
    }

    // Unit-S07-A01 / A02: the background survives a reopen; a fresh store defaults to next.
    func testUnitS07A01_backgroundSurvivesReopenAndFreshStoreDefaultsToNext() {
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertNil(store.readBackground())
        XCTAssertEqual(store.advanceDirection(), .next)
        store.saveBackgroundHex("1A2B3C")
        store.flushWrites()
        XCTAssertEqual(CoreDataLocalStore(directory: directory).readBackground(), "1A2B3C")
        XCTAssertEqual(AdvanceDirection(stored: nil), .next)
        XCTAssertEqual(AdvanceDirection(stored: "sideways"), .next, "unknown values mean the default")
        XCTAssertEqual(AdvanceDirection(stored: "previous"), .previous)
    }

    // Unit-S07-A14 storage: a version 5 store migrates keeping its background; nothing is dismissed yet;
    // saved dismissals survive a reopen.
    func testUnitS07A14_version5StoreMigratesAndGuideDismissalsSurviveReopen() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion5) { context in
            let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context)
            preferences.setValue("1A2B3C", forKey: "background")
        }
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readBackground(), "1A2B3C")
        XCTAssertEqual(store.readGuideDismissals(), GuideDismissals())
        store.saveGuide(GuideDismissals(guide: true, tapHint: false))
        store.flushWrites()
        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(reopened.readGuideDismissals(), GuideDismissals(guide: true, tapHint: false))
        XCTAssertEqual(reopened.readBackground(), "1A2B3C", "the other preferences are kept")
    }

    // Unit-S07-A25/A27 storage: a version 6 store migrates keeping its choices; the four colors and the
    // hint text are saved per attribute and survive a reopen; nothing chosen reads as nil.
    func testUnitS07A27_version6StoreMigratesAndColorsSurviveReopen() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try writeDirectly(model: CoreDataLocalStore.modelVersion6) { context in
            let preferences = NSEntityDescription.insertNewObject(forEntityName: "Preferences", into: context)
            preferences.setValue("1A2B3C", forKey: "background")
            preferences.setValue(true, forKey: "guideDismissed")
        }
        let store = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(store.readBackground(), "1A2B3C")
        XCTAssertTrue(store.readGuideDismissals().guide)
        XCTAssertNil(store.readSwipeHintText(), "no choice yet: On")
        for role in ColorRole.allCases where role != .background { XCTAssertNil(store.readColor(role)) }
        store.saveColorHex("38BDF8", for: .favorite)
        store.saveColorHex("FF453A", for: .delete)
        store.saveSwipeHintTextChoice(false)
        store.flushWrites()
        let reopened = CoreDataLocalStore(directory: directory)
        XCTAssertEqual(reopened.readColor(.favorite), "38BDF8")
        XCTAssertEqual(reopened.readColor(.delete), "FF453A")
        XCTAssertNil(reopened.readColor(.skip))
        XCTAssertEqual(reopened.readSwipeHintText(), false)
        XCTAssertEqual(reopened.readBackground(), "1A2B3C", "the other preferences are kept")
        XCTAssertNil(
            CoreDataLocalStore.modelVersion6.entitiesByName["Preferences"]?.attributesByName["swipeHintText"],
            "version 6 is kept as built")
    }

    private func writeDirectly(
        model: NSManagedObjectModel = CoreDataLocalStore.model, _ change: (NSManagedObjectContext) -> Void
    ) throws {
        let container = NSPersistentContainer(name: "Direct", managedObjectModel: model)
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: storeURL)]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        let context = container.viewContext
        change(context)
        try context.save()
        for store in container.persistentStoreCoordinator.persistentStores {
            try container.persistentStoreCoordinator.remove(store)
        }
    }
}
