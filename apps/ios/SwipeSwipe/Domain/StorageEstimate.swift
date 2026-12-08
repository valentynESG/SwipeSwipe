import Foundation

// S07-A30 and S07-A31 domain: the on-demand storage estimate for Profile and the Reset App Data port.
// Values only: identifiers, a screenshot flag and byte estimates; no Photos objects, no image data.

/// One accessible photo as the storage estimate sees it (S07-A30).
struct StorageSample: Equatable, Sendable {
    let id: AssetID
    /// Photos marks it as a screenshot (media subtype).
    let isScreenshot: Bool
    /// The existing primary still estimate (S05-A02).
    let size: ByteEstimate
}

/// The Profile storage breakdown (S07-A30). Every figure is an estimate of the original photos' sizes as
/// Photos metadata reports them, not the space deleting them would free.
struct StorageBreakdown: Equatable, Sendable {
    struct Group: Equatable, Sendable {
        /// Photos in this group, known size or not.
        var count = 0
        /// Sum of the known estimates.
        var knownBytes: Int64 = 0
    }

    struct Item: Equatable, Sendable {
        let id: AssetID
        let bytes: Int64
    }

    /// How many photos the "Largest Photos" list shows.
    static let largestCount = 20

    var screenshots = Group()
    var otherPhotos = Group()
    /// Photos whose size Photos did not report.
    var unknownCount = 0
    /// The largest known-size photos, largest first; ties by identifier so the list is stable.
    var largest: [Item] = []

    var photoCount: Int { screenshots.count + otherPhotos.count }
    var knownBytes: Int64 { screenshots.knownBytes + otherPhotos.knownBytes }

    static func compute(_ samples: [StorageSample], largestCount: Int = largestCount) -> StorageBreakdown {
        var breakdown = StorageBreakdown()
        var known: [Item] = []
        for sample in samples {
            let bytes = sample.size.bytes
            if sample.isScreenshot {
                breakdown.screenshots.count += 1
                breakdown.screenshots.knownBytes += bytes ?? 0
            } else {
                breakdown.otherPhotos.count += 1
                breakdown.otherPhotos.knownBytes += bytes ?? 0
            }
            if let bytes {
                known.append(Item(id: sample.id, bytes: bytes))
            } else {
                breakdown.unknownCount += 1
            }
        }
        known.sort { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.id.rawValue < $1.id.rawValue }
        breakdown.largest = Array(known.prefix(max(0, largestCount)))
        return breakdown
    }
}

/// Reads the storage samples of every image the app can access, on demand only (S07-A30). Implementations
/// read metadata only (no image data, no originals), never use the network, work off the main thread in
/// batches, report progress and stop when the calling task is cancelled.
@MainActor
protocol StorageEstimating: AnyObject {
    /// `known` holds estimates the app already read; those photos are not read again. Returns `nil` when
    /// cancelled. `progress` is called with (done, total) on any thread.
    func storageSamples(
        known: [AssetID: ByteEstimate], progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> [StorageSample]?
}

/// Clears every piece of app-owned local data in one save (S07-A31): preferences, appearance, review
/// progress, the queue, the journal, the deletion totals and the first-use hint dismissals. Never touches
/// Photos. A failed save changes nothing.
@MainActor
protocol AppDataResetting: AnyObject {
    func resetAppData() throws
}
