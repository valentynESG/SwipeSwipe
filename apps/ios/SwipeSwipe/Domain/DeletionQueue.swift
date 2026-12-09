import Foundation

/// Where the viewer goes after a photo is queued for deletion (P10, D04 as S04-A01 states it):
/// the adjacent unreviewed photo in the displayed order, in the preferred direction first.
enum AdvanceDirection: String, CaseIterable, Sendable {
    /// Index minus one in the displayed order. Honored when saved explicitly.
    case previous
    /// Index plus one. The default (S07-A02; previous before S07).
    case next

    static let fallback = AdvanceDirection.next

    /// Unknown or missing stored values fall back to the default.
    init(stored: String?) {
        self = stored.flatMap(AdvanceDirection.init(rawValue:)) ?? .fallback
    }
}

/// One durable pending deletion (docs/ARCHITECTURE.md Pending, limited to what S04 needs).
struct PendingEntry: Equatable, Sendable {
    let assetID: AssetID
    /// Whether the photo was reviewed before it was queued; restored when it leaves the queue.
    let previousReview: Bool
    let addedAt: Date
    /// The deletion this row belongs to while Photos is asked; `nil` otherwise.
    let operationID: UUID?
    /// The last deletion including this row was interrupted, so its result is unknown (S04-A05).
    let interrupted: Bool
}

/// What Photos says about deleting one asset now (S04-A03).
enum DeletionCheck: Equatable, Sendable {
    /// Deletable. `isLive` means the whole Live Photo, motion included, is deleted.
    case deletable(isLive: Bool)
    /// Photos does not allow deleting this asset.
    case readOnly
    /// The asset is gone or outside the authorized scope.
    case missing
}

/// The answer to one system deletion request (S04-A04, S04-A05).
enum DeletionResult: Equatable, Sendable {
    /// Photos confirmed the deletion of exactly these assets.
    case deleted(Set<AssetID>)
    /// The user cancelled the system confirmation. Nothing was deleted.
    case cancelled
    /// Photos refused or failed. Nothing was deleted.
    case failed
}

/// Inspects and deletes Photos assets. Deletion always goes through the system confirmation;
/// nothing here can bypass it (S04-A04).
@MainActor
protocol DeletionPerformer: AnyObject {
    func inspect(_ ids: [AssetID]) async -> [AssetID: DeletionCheck]
    /// Primary still byte estimates from metadata, for the journal (S05-A06). Missing keys are unknown.
    /// Never reads image data.
    func byteEstimates(_ ids: [AssetID]) async -> [AssetID: Int64]
    func delete(_ ids: [AssetID]) async -> DeletionResult
    /// Capture dates from metadata, by asset ID, for the deletion list (S07-A68). Missing keys are unknown.
    /// Never reads image data.
    func creationDates(_ ids: [AssetID]) async -> [AssetID: Date]
}

extension DeletionPerformer {
    /// Adapters without metadata dates report none; the list then shows the size only.
    func creationDates(_ ids: [AssetID]) async -> [AssetID: Date] { [:] }
}

/// How a journaled deletion ended locally.
enum DeletionOutcome: Equatable, Sendable {
    /// Photos deleted these assets: credit them once and drop their rows.
    case deleted(Set<AssetID>)
    /// Cancelled or failed: release the rows, credit nothing.
    case released
}

/// The durable queue, deletion journal and totals (S04 storage). Every call returns only after the
/// change is saved, or throws.
@MainActor
protocol QueueStore: AnyObject {
    func pendingEntries() -> [PendingEntry]
    /// Inserts the row and marks the photo reviewed in one save.
    func addPending(_ id: AssetID, previousReview: Bool, at date: Date) throws
    /// Deletes the row and restores the earlier review state in one save. Returns that state,
    /// or `nil` when the photo was not queued.
    @discardableResult
    func removePending(_ id: AssetID) throws -> Bool?
    /// Cold start (S07-A12): in one save, deletes every row not linked to a deletion and not marked
    /// interrupted, restoring each photo's review state from before it was queued. Interrupted rows stay
    /// for the owner to resolve (S04-A05). Returns the number of rows cleared.
    @discardableResult
    func clearAbandonedPending() throws -> Int
    /// Journals the immutable set of asset IDs, with the byte estimates known now, and links their
    /// rows, before Photos is asked.
    func recordDeletion(_ operationID: UUID, ids: [AssetID], estimates: [AssetID: Int64], at date: Date) throws
    /// Saves the outcome, the rows and the totals in one save. Returns the number credited: zero
    /// when the operation was already finished, so a repeated success is credited once. Only the
    /// journaled estimates of credited photos are added to the size totals (S05-A06).
    @discardableResult
    func finishDeletion(_ operationID: UUID, outcome: DeletionOutcome, at date: Date) throws -> Int
    func deletionTotals() -> DeletionTotals
    func advanceDirection() -> AdvanceDirection
    func saveAdvanceDirection(_ direction: AdvanceDirection) throws
}

/// Whether the local store opened, and a way to try again without touching the original
/// (docs/ARCHITECTURE.md: "preserve original and surface retry on failure").
enum StoreCondition: Equatable, Sendable {
    case ready
    /// The file exists but cannot be opened; it is kept as it is.
    case unreadable
    /// An older store could not be migrated; the original is kept as it is.
    case migrationFailed
}

@MainActor
protocol LocalStoreHealth: AnyObject {
    var condition: StoreCondition { get }
    /// Opens again, migrating a copy if needed. Never resets or replaces a store it cannot verify.
    func retryOpen() -> StoreCondition
}

extension QueueStore {
    func recordDeletion(_ operationID: UUID, ids: [AssetID], at date: Date) throws {
        try recordDeletion(operationID, ids: ids, estimates: [:], at: date)
    }

    func deletedTotal() -> Int { deletionTotals().deletedCount }
}
