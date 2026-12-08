import Photos
import UIKit

/// The Photos adapter: image-only fetch, scope and ordering, byte estimates for largest first, change
/// observation and offline renditions. Fetch state (`current`, `entries`, `order`, `scope`, `sizes`,
/// `generation`) is confined to `queue`; the sink and
/// request bookkeeping are guarded by `lock`. Photos callbacks arrive on arbitrary threads, so members
/// stay nonisolated. The main-actor port conformances are declared in extensions to avoid inferring
/// main-actor isolation for the whole class.
final class PhotoKitLibrary: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "org.swipeswipe.photokit", qos: .userInitiated)
    private let imageManager = PHCachingImageManager()

    private var sink: (@Sendable (LibrarySnapshot) -> Void)?
    // Confined to `queue`.
    private var current: PHFetchResult<PHAsset>?
    private var entries: [AssetEntry] = []
    private var order: DisplayOrder = .fallback
    private var scope: LibraryScope = .all
    /// Media filter, grouping and group sort (S07-A33).
    private var presentation = GalleryPresentation()
    /// By Similarity prints (S07-A35), memory only; `nil` values mean not comparable. Dropped for changed photos.
    private var prints: [AssetID: SimilarityPrint?] = [:]
    /// Bumped to cancel a running comparison: each batch's result checks it before it is kept.
    private var printSerial = 0
    private var lastPrintPublish: TimeInterval = 0
    /// Vision work runs here, apart from `queue`, so thumbnail requests are never held up behind it.
    private let analysisQueue = DispatchQueue(label: "org.swipeswipe.similarity", qos: .utility)
    /// Byte estimates read so far (S05-A02). Kept in memory only; dropped for changed photos.
    private var sizes: [AssetID: ByteEstimate] = [:]
    /// Bumped to cancel a running size scan: each batch checks it before reading.
    private var scanSerial = 0
    private var lastSizePublish: TimeInterval = 0
    private var generation = 0
    private var registered = false
    private var requests: [RequestToken: PHImageRequestID] = [:]
    private var finishedEarly: Set<RequestToken> = []
    private var cancelledEarly: Set<RequestToken> = []

    override init() {
        super.init()
        imageManager.allowsCachingHighQualityImages = false
    }

    deinit {
        if registered { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    }

    // MARK: Options (S01-A03, S01-A05; asserted by integration tests)

    /// Images only; hidden assets excluded; burst representatives only;
    /// the user's library plus readable shared and synced assets.
    static func fetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        // A starting order only: AssetOrdering decides the published order, unknown dates last
        // and identifiers ascending for ties (S02-A03).
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = false
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        return options
    }

    /// Local only: never downloads. Current version shows edits; Live, RAW and animated assets
    /// return their still, preview or poster image from `requestImage`.
    static func thumbnailOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.isSynchronous = false
        options.version = .current
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        return options
    }

    /// The viewer's single image: the same local-only rules, aspect fit, current edit (S02-A01).
    static func viewerOptions() -> PHImageRequestOptions {
        let options = thumbnailOptions()
        options.resizeMode = .exact
        return options
    }

    /// Reads identifiers, creation dates and the Favorite flag (S07-A11) only: no image data and no
    /// other metadata.
    static func entries(of result: PHFetchResult<PHAsset>) -> [AssetEntry] {
        var entries: [AssetEntry] = []
        entries.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            entries.append(
                AssetEntry(
                    id: AssetID(rawValue: asset.localIdentifier), date: asset.creationDate,
                    isFavorite: asset.isFavorite, isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot)))
        }
        return entries
    }

    static func outcome(image: UIImage?, info: [AnyHashable: Any]?) -> RenditionOutcome {
        let info = info ?? [:]
        if (info[PHImageCancelledKey] as? Bool) == true { return .cancelled }
        if let image {
            return .image(DecodedImage(image: image), degraded: (info[PHImageResultIsDegradedKey] as? Bool) == true)
        }
        if (info[PHImageResultIsInCloudKey] as? Bool) == true { return .unavailable }
        return .failed
    }

    // MARK: AssetSource

    func activate(order: DisplayOrder, scope: LibraryScope, _ sink: @escaping @Sendable (LibrarySnapshot) -> Void) {
        lock.lock()
        self.sink = sink
        let needsRegistration = !registered
        registered = true
        lock.unlock()
        if needsRegistration { PHPhotoLibrary.shared().register(self) }
        queue.async { [weak self] in self?.initialFetch(order: order, scope: scope) }
    }

    func setOrder(_ order: DisplayOrder) {
        queue.async { [weak self] in self?.reorder(order) }
    }

    func setScope(_ scope: LibraryScope) {
        queue.async { [weak self] in self?.rescope(scope) }
    }

    func setPresentation(_ presentation: GalleryPresentation) {
        queue.async { [weak self] in self?.represent(presentation) }
    }

    func deactivate() {
        lock.lock()
        sink = nil
        let outstanding = Array(requests.values)
        requests = [:]
        finishedEarly = []
        cancelledEarly = []
        let wasRegistered = registered
        registered = false
        lock.unlock()
        if wasRegistered { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
        outstanding.forEach(imageManager.cancelImageRequest)
        imageManager.stopCachingImagesForAllAssets()
        queue.async { [weak self] in self?.dropFetch() }
    }

    private var currentSink: (@Sendable (LibrarySnapshot) -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        return sink
    }

    // The members below run on `queue`.

    private func dropFetch() {
        guard currentSink == nil else { return }
        current = nil
        entries = []
        sizes = [:]
        scanSerial += 1
        prints = [:]
        printSerial += 1
        generation = 0
    }

    private func initialFetch(order: DisplayOrder, scope: LibraryScope) {
        guard currentSink != nil else { return }
        let result = PHAsset.fetchAssets(with: Self.fetchOptions())
        current = result
        entries = Self.entries(of: result)
        self.order = order
        self.scope = scope
        generation = 0
        publish(invalidated: [])
        startSizeScan()
        startSimilarityScan()
    }

    private func represent(_ presentation: GalleryPresentation) {
        guard presentation != self.presentation else { return }
        self.presentation = presentation
        guard current != nil else { return }
        // The same photos stay valid; only the filter, grouping or their order changed.
        publish(invalidated: [], rearranged: true)
        startSizeScan()
        startSimilarityScan()
    }

    private func reorder(_ order: DisplayOrder) {
        guard current != nil, order != self.order else { return }
        self.order = order
        publish(invalidated: [], rearranged: true)
        startSizeScan()
    }

    private func rescope(_ scope: LibraryScope) {
        guard current != nil, scope != self.scope else { return }
        self.scope = scope
        // Every rendition stays valid: the same photos, some of them no longer shown.
        publish(invalidated: [])
        startSizeScan()
        startSimilarityScan()
    }

    private func publish(invalidated: Set<AssetID>?, rearranged: Bool = false) {
        guard let sink = currentSink else { return }
        generation += 1
        let presented = PresentedLibrary.arrange(
            entries, order: order, scope: scope, sizes: sizes, presentation: presentation, prints: prints)
        let arranged = presented.entries
        var snapshot = LibrarySnapshot(
            generation: generation, assets: OrderedAssetList(arranged), invalidated: invalidated, order: order)
        snapshot.scope = scope
        snapshot.presentation = presentation
        snapshot.groups = presented.groups
        if presented.similarityPending {
            let missing = PresentedLibrary.missingPrints(
                entries, scope: scope, presentation: presentation, prints: prints
            ).count
            snapshot.similarityProgress = SimilarityProgress(done: arranged.count - missing, total: arranged.count)
        }
        snapshot.availableCount = entries.count
        snapshot.isRearrangement = rearranged
        // Photo sort applies only to the flat view (S07-A32).
        if order == .largestFirst, !presentation.isGrouped {
            snapshot.sizes = sizes
            snapshot.sizesPending = SizeScan.missing(in: arranged, sizes: sizes).count
        }
        sink(snapshot)
    }

    // MARK: Byte estimates (S05-A02): metadata only, in-scope only, cancellable batches of 128

    /// Cancels any running scan and, while largest first is shown, reads the missing in-scope
    /// estimates in batches. Each batch is a separate queue item, so rendition requests interleave.
    private func startSizeScan() {
        scanSerial += 1
        guard order == .largestFirst, !presentation.isGrouped, currentSink != nil else { return }
        let missing = SizeScan.missing(in: LibraryArrangement.scoped(entries, scope: scope), sizes: sizes)
        guard !missing.isEmpty else { return }
        lastSizePublish = ProcessInfo.processInfo.systemUptime
        scanBatches(SizeScan.batches(missing)[...], serial: scanSerial)
    }

    private func scanBatches(_ batches: ArraySlice<ArraySlice<AssetID>>, serial: Int) {
        queue.async { [weak self] in
            guard let self, serial == self.scanSerial, self.currentSink != nil, let batch = batches.first else { return }
            let read = PhotoKitSizes.estimates(for: batch.map(\.rawValue))
            for id in batch where self.sizes[id] == nil {
                // Photos no longer knows it: unknown until a change says otherwise.
                self.sizes[id] = read[id] ?? .unknown
            }
            let rest = batches.dropFirst()
            let now = ProcessInfo.processInfo.systemUptime
            // Arriving estimates are published at most twice a second, and once at the end.
            if rest.isEmpty || now - self.lastSizePublish >= 0.5 {
                self.lastSizePublish = now
                self.publish(invalidated: [], rearranged: true)
            }
            self.scanBatches(rest, serial: serial)
        }
    }

    // MARK: By Similarity (S07-A35): local thumbnails only, Vision on `analysisQueue`, batches of 16

    static let printBatchSize = 16

    /// Cancels any running comparison and, while By Similarity is shown, compares the screenshots that have
    /// no print yet, newest first. Results are kept only if no newer comparison started meanwhile.
    private func startSimilarityScan() {
        printSerial += 1
        guard currentSink != nil else { return }
        let missing = PresentedLibrary.missingPrints(entries, scope: scope, presentation: presentation, prints: prints)
        guard !missing.isEmpty else { return }
        lastPrintPublish = ProcessInfo.processInfo.systemUptime
        comparePrints(SizeScan.batches(missing, size: Self.printBatchSize)[...], serial: printSerial)
    }

    private func comparePrints(_ batches: ArraySlice<ArraySlice<AssetID>>, serial: Int) {
        guard serial == printSerial, currentSink != nil, let batch = batches.first else { return }
        let manager = imageManager
        analysisQueue.async { [weak self] in
            var read: [AssetID: SimilarityPrint?] = [:]
            autoreleasepool {
                let ids = batch.map(\.rawValue)
                PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { asset, _, _ in
                    read[AssetID(rawValue: asset.localIdentifier)] = VisionScreenshotPrints.print(
                        for: asset, manager: manager)
                }
            }
            self?.queue.async { [weak self] in
                guard let self, serial == self.printSerial else { return }
                for id in batch where self.prints[id] == nil {
                    // Photos no longer knows it, or no local thumbnail: not compared.
                    self.prints[id] = .some(read[id] ?? nil)
                }
                let rest = batches.dropFirst()
                let now = ProcessInfo.processInfo.systemUptime
                // Progress is published at most twice a second; the groups once, at the end.
                if rest.isEmpty || now - self.lastPrintPublish >= 0.5 {
                    self.lastPrintPublish = now
                    self.publish(invalidated: [], rearranged: true)
                }
                self.comparePrints(rest, serial: serial)
            }
        }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        queue.async { [weak self] in self?.applyChange(changeInstance) }
    }

    private func applyChange(_ changeInstance: PHChange) {
        guard let current, let details = changeInstance.changeDetails(for: current) else { return }
        let after = details.fetchResultAfterChanges
        let invalidated: Set<AssetID>?
        if details.hasIncrementalChanges {
            let touched = details.removedObjects + details.changedObjects
            invalidated = Set(touched.map { AssetID(rawValue: $0.localIdentifier) })
        } else {
            invalidated = nil
        }
        self.current = after
        entries = Self.entries(of: after)
        // Edited, removed or revoked photos lose their estimates; new ones have none yet (S05-A05).
        SizeScan.invalidate(&sizes, invalidated)
        if let invalidated {
            for id in invalidated { prints[id] = nil }
        } else {
            prints = [:]
        }
        publish(invalidated: invalidated)
        startSizeScan()
        startSimilarityScan()
    }

    // MARK: RenditionLoader

    func requestThumbnail(
        _ token: RequestToken,
        for id: AssetID,
        size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        queue.async { [weak self] in
            self?.startRequest(
                token, id: id, size: size, contentMode: .aspectFill, options: Self.thumbnailOptions(), deliver: deliver)
        }
    }

    func requestViewerImage(
        _ token: RequestToken,
        for id: AssetID,
        size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        queue.async { [weak self] in
            self?.startRequest(
                token, id: id, size: size, contentMode: .aspectFit, options: Self.viewerOptions(), deliver: deliver)
        }
    }

    private func startRequest(
        _ token: RequestToken,
        id: AssetID,
        size: PixelSize,
        contentMode: PHImageContentMode,
        options: PHImageRequestOptions,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        lock.lock()
        let cancelled = cancelledEarly.remove(token) != nil || sink == nil
        lock.unlock()
        if cancelled {
            deliver(token, .cancelled)
            return
        }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id.rawValue], options: nil).firstObject else {
            deliver(token, .failed)
            return
        }
        let requestID = imageManager.requestImage(
            for: asset,
            targetSize: CGSize(width: size.width, height: size.height),
            contentMode: contentMode,
            options: options
        ) { [weak self] image, info in
            let outcome = Self.outcome(image: image, info: info)
            if case .image(_, degraded: true) = outcome {
                deliver(token, outcome)
                return
            }
            self?.markFinished(token)
            deliver(token, outcome)
        }
        lock.lock()
        if finishedEarly.remove(token) == nil {
            requests[token] = requestID
        }
        lock.unlock()
    }

    private func markFinished(_ token: RequestToken) {
        lock.lock()
        if requests.removeValue(forKey: token) == nil {
            finishedEarly.insert(token)
        }
        lock.unlock()
    }

    func cancel(_ token: RequestToken) {
        lock.lock()
        let requestID = requests.removeValue(forKey: token)
        if requestID == nil { cancelledEarly.insert(token) }
        lock.unlock()
        if let requestID { imageManager.cancelImageRequest(requestID) }
    }

    func updatePreheat(start: [AssetID], stop: [AssetID], size: PixelSize) {
        queue.async { [weak self] in
            self?.preheat(start: start, stop: stop, size: size)
        }
    }

    private func preheat(start: [AssetID], stop: [AssetID], size: PixelSize) {
        let target = CGSize(width: size.width, height: size.height)
        let options = Self.thumbnailOptions()
        if !stop.isEmpty {
            imageManager.stopCachingImages(
                for: Self.assets(stop), targetSize: target, contentMode: .aspectFill, options: options)
        }
        if !start.isEmpty {
            imageManager.startCachingImages(
                for: Self.assets(start), targetSize: target, contentMode: .aspectFill, options: options)
        }
    }

    func stopAllPreheating() {
        imageManager.stopCachingImagesForAllAssets()
    }

    private static func assets(_ ids: [AssetID]) -> [PHAsset] {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids.map(\.rawValue), options: nil)
        return result.objects(at: IndexSet(integersIn: 0..<result.count))
    }
}

extension PhotoKitLibrary: AssetSource {}
extension PhotoKitLibrary: RenditionLoader {}
