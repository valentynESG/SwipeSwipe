import Photos

/// The Profile storage estimate (S07-A30), read only when the user asks. One fetch of every accessible
/// image with the gallery's options (images only, the same eligibility, limited access respected), then
/// per photo the screenshot subtype and the existing primary still estimate (`PhotoKitSizes`): resource
/// metadata only. No image request, no original bytes, no network. Runs off the main thread in batches of
/// `SizeScan.batchSize` and stops between batches when the calling task is cancelled. Identifiers stay in
/// memory and are never logged.
final class PhotoKitStorageEstimate: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.swipeswipe.storage-estimate", qos: .utility)

    private static func read(
        known: [AssetID: ByteEstimate], isCancelled: @Sendable () -> Bool,
        progress: @Sendable (Int, Int) -> Void
    ) -> [StorageSample]? {
        let result = PHAsset.fetchAssets(with: PhotoKitLibrary.fetchOptions())
        let total = result.count
        var samples: [StorageSample] = []
        samples.reserveCapacity(total)
        progress(0, total)
        var start = 0
        while start < total {
            if isCancelled() { return nil }
            let end = min(start + SizeScan.batchSize, total)
            autoreleasepool {
                result.enumerateObjects(at: IndexSet(integersIn: start..<end), options: []) { asset, _, _ in
                    let id = AssetID(rawValue: asset.localIdentifier)
                    let size = known[id] ?? PhotoKitSizes.estimate(of: asset)
                    samples.append(
                        StorageSample(
                            id: id, isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot), size: size))
                }
            }
            start = end
            progress(start, total)
        }
        return isCancelled() ? nil : samples
    }

    fileprivate func run(
        known: [AssetID: ByteEstimate], progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> [StorageSample]? {
        let cancelled = CancelFlag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(
                        returning: Self.read(known: known, isCancelled: { cancelled.isSet }, progress: progress))
                }
            }
        } onCancel: {
            cancelled.set()
        }
    }
}

extension PhotoKitStorageEstimate: StorageEstimating {
    func storageSamples(
        known: [AssetID: ByteEstimate], progress: @escaping @Sendable (Int, Int) -> Void
    ) async -> [StorageSample]? {
        await run(known: known, progress: progress)
    }
}

/// A thread-safe cancellation flag checked between batches.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }
}
