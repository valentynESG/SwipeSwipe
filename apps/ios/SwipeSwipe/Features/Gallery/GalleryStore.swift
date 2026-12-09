import UIKit

/// Main-actor owner of authorization routing, the authorized image list, its scope and order, byte
/// estimates for largest first, and grid renditions (S01, S02-A03, S05-A01, S05-A02).
/// Photos objects stay in the adapter; this store sees only value snapshots.
@MainActor
final class GalleryStore: ObservableObject {
    struct Limits {
        var maxActiveRequests = 12
        /// Room for about 120 queued thumbnails at the grid size besides the visible grid (S07-A57).
        var cacheCostLimit = 64 * 1024 * 1024
        /// Rows preheated around the visible part of a list such as the queue screen (S07-A57).
        var maxListPreheatExtra = 40
        var maxPreheatExtra = 120
    }

    enum Content: Equatable {
        case loading
        /// The authorized set has no images.
        case empty
        /// Every image was requested and none is on this device.
        case allUnavailable
        case items
    }

    enum Filter: Equatable {
        case all
        /// Items discovered unavailable or failed by an attempted local request.
        case unavailable
    }

    @Published private(set) var authorization: PhotoAuthorization = .notDetermined
    @Published private(set) var screen: AccessScreen = .explain
    @Published private(set) var assets: any AssetList = EmptyAssetList()
    @Published private(set) var hasLoadedLibrary = false
    @Published private(set) var phases: [AssetID: RenditionPhase] = [:]
    /// Discovery order; only assets whose attempted rendition was unavailable or failed.
    @Published private(set) var unavailableIDs: [AssetID] = []
    @Published var filter: Filter = .all
    @Published private(set) var sort: DisplayOrder
    /// A sort is being arranged and took longer than `sortLoaderDelay` (S07-A69); the current grid stays.
    @Published private(set) var isSorting = false
    /// How long a sort may take before the inline loader shows; tests shorten it.
    var sortLoaderDelay: TimeInterval = 0.3
    /// All photos or the latest N (S05-A01).
    @Published private(set) var scope: LibraryScope
    /// Authorized eligible photos before the scope.
    @Published private(set) var availableCount = 0
    /// Byte estimates read so far; only while largest first is shown (S05-A02).
    @Published private(set) var sizes: [AssetID: ByteEstimate] = [:]
    /// In-scope photos whose estimate is still being read.
    @Published private(set) var sizesPending = 0
    /// A request for the grid to scroll to an asset, for example the anchor after a sort change.
    @Published private(set) var scrollTarget: ScrollTarget?
    /// Media filter, grouping and group sort (S07-A32 to S07-A34); independent of `sort`.
    @Published private(set) var presentation: GalleryPresentation
    /// Sections of `assets` while grouped; `nil` for the flat grid (S07-A33).
    @Published private(set) var groups: [AssetGroup]?
    /// By Similarity is still comparing screenshots (S07-A35).
    @Published private(set) var similarityProgress: SimilarityProgress?

    struct ScrollTarget: Equatable {
        let id: AssetID
        let serial: Int
    }

    /// Called on the main actor after each applied snapshot, with the list it replaced.
    var snapshotApplied: ((_ previous: any AssetList, _ snapshot: LibrarySnapshot) -> Void)?
    /// A photo to show once the gallery holds it (S07-A68), with what to do then.
    private var pendingFocus: (id: AssetID, show: (AssetID) -> Void)?
    /// Called when access is revoked and every asset was dropped.
    var libraryRevoked: (() -> Void)?

    private(set) var thumbnailSize = PixelSize(width: 256, height: 256)

    private let authorizer: PhotoAuthorizing
    private let source: AssetSource
    private let loader: RenditionLoader
    private let system: SystemAccessActions
    private let limits: Limits
    private let preferences: LocalStateStore?
    private var cache: ThumbnailCache
    private var pendingAnchor: AssetID?
    /// Reset App Data (S07-A31): scroll to the first photo once the default arrangement arrives.
    private var scrollsToTop = false
    private var scrollSerial = 0

    private var started = false
    private var requestInFlight = false
    private var sourceActive = false
    /// The order of the last applied snapshot; `nil` before the first one of an activation.
    private var shownOrder: DisplayOrder?
    private var sortLoader: Task<Void, Never>?
    /// Invalidations of snapshots skipped because a newer sort was requested; an inner `nil` means a full purge.
    private var skippedInvalidated: Set<AssetID>?? = .none
    private var activationEpoch = 0
    private var generation = 0

    private var nextToken: UInt64 = 0
    private var active: [RequestToken: AssetID] = [:]
    private var tokens: [AssetID: RequestToken] = [:]
    private var queue: [AssetID] = []
    /// Visible cells by identity, reference-counted so appear/disappear ordering cannot drop one.
    private var visible: [AssetID: (count: Int, index: Int)] = [:]
    private var preheated: Set<AssetID> = []
    private var preheatRange: Range<Int> = 0..<0
    /// Identifiers already resolved for the current preheat window, so moving it resolves only new indices.
    private var preheatIndexIDs: [Int: AssetID] = [:]

    init(
        authorizer: PhotoAuthorizing,
        source: AssetSource,
        loader: RenditionLoader,
        system: SystemAccessActions,
        limits: Limits = Limits(),
        sort: DisplayOrder = .fallback,
        scope: LibraryScope = .all,
        presentation: GalleryPresentation = GalleryPresentation(),
        preferences: LocalStateStore? = nil
    ) {
        self.sort = sort
        self.presentation = presentation
        self.scope = scope
        self.preferences = preferences
        self.authorizer = authorizer
        self.source = source
        self.loader = loader
        self.system = system
        self.limits = limits
        self.cache = ThumbnailCache(costLimit: limits.cacheCostLimit)
    }

    // MARK: Derived state

    var isLimited: Bool { authorization == .limited }
    var activeRequestCount: Int { active.count }
    var cachedImageCount: Int { cache.count }
    /// Decoded bytes held by the thumbnail cache; never above `Limits.cacheCostLimit` (S06-A03).
    var cachedImageCost: Int { cache.totalCost }
    var preheatedIDs: Set<AssetID> { preheated }

    func phase(for id: AssetID) -> RenditionPhase { phases[id] ?? .unknown }
    func image(for id: AssetID) -> UIImage? { cache.peek(id) }

    var content: Content {
        guard hasLoadedLibrary else { return .loading }
        if assets.count == 0 { return .empty }
        let allTried = unavailableIDs.count >= assets.count
        if allTried, unavailableIDs.allSatisfy({ phase(for: $0) == .unavailable }) { return .allUnavailable }
        return .items
    }

    // MARK: Authorization (S01-A01, S01-A02)

    func start() {
        guard !started else { return }
        started = true
        refreshAuthorization()
    }

    /// Refetches authorization; never prompts.
    func refreshAuthorization() {
        guard !requestInFlight else { return }
        apply(authorization: authorizer.currentStatus())
    }

    /// Requests read/write access once, only from the explanation's Continue.
    func requestAccess() async {
        guard !requestInFlight, authorizer.currentStatus() == .notDetermined else {
            refreshAuthorization()
            return
        }
        requestInFlight = true
        screen = .requesting
        let result = await authorizer.requestReadWrite()
        requestInFlight = false
        apply(authorization: result)
    }

    func openSettings() {
        guard screen == .denied else { return }
        system.openSettings()
    }

    func manageSelection() {
        guard authorization == .limited else { return }
        system.presentLimitedLibraryPicker()
    }

    private func apply(authorization status: PhotoAuthorization) {
        authorization = status
        screen = AccessScreen(status)
        if status.allowsBrowsing {
            activateSource()
        } else {
            revokeEverything()
        }
    }

    // MARK: Library snapshots (S01-A05)

    private func activateSource() {
        guard !sourceActive else { return }
        sourceActive = true
        activationEpoch += 1
        generation = 0
        // A new or ended activation: no earlier sort can finish, so the loader clears (S07-A69).
        finishSortLoader()
        shownOrder = nil
        skippedInvalidated = .none
        let epoch = activationEpoch
        source.activate(order: sort, scope: scope) { [weak self] snapshot in
            Task { @MainActor [weak self] in
                self?.apply(snapshot, epoch: epoch)
            }
        }
        if presentation != GalleryPresentation() { source.setPresentation(presentation) }
    }

    /// Applies a snapshot from the current activation; stale or repeated generations are ignored.
    func apply(_ snapshot: LibrarySnapshot, epoch: Int? = nil) {
        guard sourceActive, (epoch ?? activationEpoch) == activationEpoch, snapshot.generation > generation else {
            return
        }
        // Only the latest sort is applied (S07-A69): a snapshot arranged for an older order is skipped, and its
        // invalidations are carried to the next applied one so no stale thumbnail survives.
        if shownOrder != nil, snapshot.order != sort {
            let skippedContiguous = snapshot.generation == generation + 1
            generation = snapshot.generation
            switch skippedInvalidated {
            case .none:
                skippedInvalidated = .some(skippedContiguous ? snapshot.invalidated : nil)
            case let .some(earlier?):
                skippedInvalidated = .some(skippedContiguous ? snapshot.invalidated.map { earlier.union($0) } : nil)
            case .some(nil):
                break
            }
            return
        }
        var contiguous = snapshot.generation == generation + 1
        generation = snapshot.generation
        var invalidatedNow = snapshot.invalidated
        switch skippedInvalidated {
        case .none: break
        case let .some(earlier?): invalidatedNow = invalidatedNow.map { earlier.union($0) }
        case .some(nil): contiguous = false
        }
        skippedInvalidated = .none
        shownOrder = snapshot.order
        if snapshot.order == sort { finishSortLoader() }
        let previous = assets
        // Arriving estimates move photos: keep the first visible one in view unless an anchor is set.
        let keep = pendingAnchor ?? (snapshot.isRearrangement ? firstVisibleID : nil)
        assets = snapshot.assets
        availableCount = snapshot.availableCount ?? snapshot.assets.count
        sizes = snapshot.sizes
        sizesPending = snapshot.sizesPending
        groups = snapshot.groups
        similarityProgress = snapshot.similarityProgress
        preheatIndexIDs = [:]
        hasLoadedLibrary = true
        if contiguous, let invalidated = invalidatedNow {
            purge(invalidated)
            requestVisibleAgain()
        } else {
            purgeAllRenditions()
            requestVisibleAgain()
        }
        updatePreheat(force: true)
        let current = snapshot.order == sort && snapshot.scope == scope && snapshot.presentation == presentation
        if scrollsToTop, current {
            scrollsToTop = false
            pendingAnchor = nil
            if assets.count > 0 { scroll(to: assets.id(at: 0)) }
        } else if current, let anchor = keep {
            pendingAnchor = nil
            if assets.index(of: anchor) != nil { scroll(to: anchor) }
        }
        snapshotApplied?(previous, snapshot)
        if current, let focus = pendingFocus {
            pendingFocus = nil
            // Still not shown once every filter is off: the photo left the library, so nothing opens.
            if assets.index(of: focus.id) != nil {
                scroll(to: focus.id)
                focus.show(focus.id)
            }
        }
    }

    // MARK: Sort (S02-A03)

    /// Changes the date order, persists it and keeps `anchor` (the active photo) or else the first
    /// visible grid item in view. Thumbnails stay cached: the assets are the same.
    func setSort(_ order: DisplayOrder, anchor: AssetID? = nil) {
        guard order != sort else { return }
        sort = order
        preferences?.save(sort: order)
        pendingAnchor = anchor ?? firstVisibleID
        guard sourceActive else { return }
        source.setOrder(order)
        startSortLoader()
    }

    /// Shows the inline loader only when arranging takes noticeably long; a newer sort restarts the wait, and
    /// returning to the shown order cancels it (S07-A69).
    private func startSortLoader() {
        sortLoader?.cancel()
        guard shownOrder != sort else {
            finishSortLoader()
            return
        }
        let delay = sortLoaderDelay
        sortLoader = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, delay) * 1_000_000_000))
            guard !Task.isCancelled, let self, self.sourceActive, self.shownOrder != self.sort else { return }
            self.isSorting = true
        }
    }

    private func finishSortLoader() {
        sortLoader?.cancel()
        sortLoader = nil
        if isSorting { isSorting = false }
    }

    /// Changes the scope, persists it and keeps `anchor` (the active photo) or the first visible item
    /// in view when it stays in scope (S05-A01). Invalid input never reaches here: see `LibraryScope.parse`.
    func setScope(_ newScope: LibraryScope, anchor: AssetID? = nil) {
        if case let .latest(count) = newScope, count <= 0 { return }
        guard newScope != scope else { return }
        scope = newScope
        preferences?.save(scope: newScope)
        pendingAnchor = anchor ?? firstVisibleID
        if sourceActive { source.setScope(newScope) }
    }

    /// Reset App Data (S07-A31): first-launch sort and scope, every photo shown, the grid at its top. The
    /// store was already cleared, so nothing is saved: a missing preference is the default.
    func resetToDefaults() {
        filter = .all
        let changed = sort != .fallback || scope != .all || presentation != GalleryPresentation()
        sort = .fallback
        scope = .all
        presentation = GalleryPresentation()
        pendingAnchor = nil
        if changed, sourceActive {
            scrollsToTop = true
            source.setOrder(.fallback)
            source.setScope(.all)
            source.setPresentation(GalleryPresentation())
        } else if assets.count > 0 {
            scroll(to: assets.id(at: 0))
        }
    }

    // MARK: Filters and grouping (S07-A32 to S07-A34)

    /// The photo sort applies to the flat grid only; groups have their own order.
    var isGrouped: Bool { presentation.isGrouped }

    func setMedia(_ media: MediaFilter, anchor: AssetID? = nil) {
        var next = presentation
        next.media = media
        setPresentation(next, anchor: anchor)
    }

    func setGrouping(_ grouping: Grouping, anchor: AssetID? = nil) {
        var next = presentation
        next.grouping = grouping
        setPresentation(next, anchor: anchor)
    }

    func setGroupOrder(_ order: GroupOrder, anchor: AssetID? = nil) {
        var next = presentation
        next.groupOrder = order
        setPresentation(next, anchor: anchor)
    }

    /// One value changes; the others, and the photo sort, stay as they are (S07-A34).
    private func setPresentation(_ next: GalleryPresentation, anchor: AssetID?) {
        guard next != presentation else { return }
        presentation = next
        preferences?.save(presentation: next)
        pendingAnchor = anchor ?? firstVisibleID
        if sourceActive { source.setPresentation(next) }
    }

    /// Unavailable Only shows the unavailable photos among those the media filter keeps (S07-A33).
    var shownUnavailableIDs: [AssetID] {
        guard presentation.media != .all else { return unavailableIDs }
        return unavailableIDs.filter { assets.index(of: $0) != nil }
    }

    /// Brings `id` into view by asset ID (S07-A68). When the current filters or scope hide it, the gallery
    /// switches to All Photos (media, availability and scope back to all; grouping and sort kept) and shows the
    /// photo when the new snapshot arrives. A later request replaces an earlier one.
    func focus(on id: AssetID, show: @escaping (AssetID) -> Void) {
        filter = .all
        if assets.index(of: id) != nil {
            pendingFocus = nil
            scroll(to: id)
            show(id)
            return
        }
        pendingFocus = (id, show)
        let hiddenByMedia = presentation.media != .all
        let hiddenByScope = scope != .all
        if hiddenByMedia { setMedia(.all, anchor: id) }
        if hiddenByScope { setScope(.all, anchor: id) }
        if !hiddenByMedia, !hiddenByScope { pendingFocus = nil }
    }

    /// The photo's estimate for display: `nil` while not read yet.
    func size(of id: AssetID) -> ByteEstimate? { sizes[id] }

    /// Asks the grid to bring `id` into view.
    func scroll(to id: AssetID) {
        scrollSerial += 1
        scrollTarget = ScrollTarget(id: id, serial: scrollSerial)
    }

    private var firstVisibleID: AssetID? {
        visible.filter { $0.value.index >= 0 }.min { $0.value.index < $1.value.index }?.key
    }

    private func revokeEverything() {
        if sourceActive {
            source.deactivate()
            sourceActive = false
        }
        activationEpoch += 1
        generation = 0
        // A new or ended activation: no earlier sort can finish, so the loader clears (S07-A69).
        finishSortLoader()
        shownOrder = nil
        skippedInvalidated = .none
        purgeAllRenditions()
        visible = [:]
        assets = EmptyAssetList()
        availableCount = 0
        sizes = [:]
        groups = nil
        similarityProgress = nil
        sizesPending = 0
        hasLoadedLibrary = false
        filter = .all
        pendingAnchor = nil
        libraryRevoked?()
    }

    private func purge(_ ids: Set<AssetID>) {
        guard !ids.isEmpty else { return }
        for id in ids {
            cancelRequest(for: id)
            cache.remove(id)
            phases[id] = nil
        }
        unavailableIDs.removeAll { ids.contains($0) }
        let stop = preheated.intersection(ids)
        if !stop.isEmpty {
            preheated.subtract(stop)
            loader.updatePreheat(start: [], stop: Array(stop), size: thumbnailSize)
        }
    }

    private func purgeAllRenditions() {
        for token in active.keys {
            loader.cancel(token)
        }
        active = [:]
        tokens = [:]
        queue = []
        cache.removeAll()
        phases = [:]
        unavailableIDs = []
        if !preheated.isEmpty || preheatRange != 0..<0 {
            loader.stopAllPreheating()
        }
        preheated = []
        listPreheated = []
        preheatRange = 0..<0
        preheatIndexIDs = [:]
    }

    /// Re-requests visible cells whose identity is unchanged at their index (for example an edited photo).
    /// Cells whose asset moved get a fresh appear callback; removed ones stop being tracked.
    /// Non-grid cells (index -1: filmstrip, revealed photo, queue rows, unavailable list) are keyed by
    /// identity, never get a new appear callback, and are requested again while their photo is still in
    /// the library. Without this, a purge after a library change (a favorite, an edit, a generation gap)
    /// left filmstrip tiles empty under their selection outline (S07-A06).
    private func requestVisibleAgain() {
        for (id, entry) in visible {
            if entry.index >= 0, assets.id(at: entry.index) == id {
                requestIfNeeded(id)
            } else if entry.index >= 0 {
                visible[id] = nil
            } else if assets.index(of: id) != nil {
                requestIfNeeded(id)
            }
        }
    }

    // MARK: Thumbnails (S01-A03, S01-A04)

    func configureGrid(cellPixelSize: PixelSize) {
        guard cellPixelSize != thumbnailSize, cellPixelSize.width > 0, cellPixelSize.height > 0 else { return }
        thumbnailSize = cellPixelSize
        purgeAllRenditions()
        requestVisibleAgain()
    }

    func thumbnailAppeared(_ id: AssetID, at index: Int) {
        let count = (visible[id]?.count ?? 0) + 1
        visible[id] = (count, index)
        // Shown again: most recently used, so newer inserts evict it last (S07-A06).
        _ = cache.image(for: id)
        requestIfNeeded(id)
        updatePreheat(force: false)
    }

    func thumbnailDisappeared(_ id: AssetID) {
        guard let entry = visible[id] else { return }
        if entry.count > 1 {
            visible[id] = (entry.count - 1, entry.index)
            return
        }
        visible[id] = nil
        if tokens[id] != nil || queue.contains(id) {
            cancelRequest(for: id)
            if phase(for: id) == .requesting { phases[id] = nil }
        }
    }

    /// Requests again a rendition that was unavailable or failed. Still local only.
    func retry(_ id: AssetID) {
        let current = phase(for: id)
        guard current == .unavailable || current == .failed else { return }
        phases[id] = nil
        requestIfNeeded(id)
    }

    func retryAllUnavailable() {
        for id in unavailableIDs {
            retry(id)
        }
    }

    private func requestIfNeeded(_ id: AssetID) {
        guard sourceActive, !id.rawValue.isEmpty, tokens[id] == nil, !queue.contains(id) else { return }
        switch phase(for: id) {
        case .unknown:
            phases[id] = .requesting
        case .preview:
            break
        case .localFinal:
            if cache.contains(id) { return }
            phases[id] = .requesting
        case .requesting, .unavailable, .failed:
            return
        }
        queue.append(id)
        pump()
    }

    private func pump() {
        while active.count < limits.maxActiveRequests, !queue.isEmpty {
            let id = queue.removeFirst()
            nextToken += 1
            let token = RequestToken(rawValue: nextToken)
            active[token] = id
            tokens[id] = token
            loader.requestThumbnail(token, for: id, size: thumbnailSize) { [weak self] token, outcome in
                Task { @MainActor [weak self] in
                    self?.receive(token, outcome)
                }
            }
        }
    }

    private func cancelRequest(for id: AssetID) {
        queue.removeAll { $0 == id }
        if let token = tokens.removeValue(forKey: id) {
            active[token] = nil
            loader.cancel(token)
        }
        pump()
    }

    /// Handles one loader callback. Unknown, cancelled or already-finished tokens are ignored.
    func receive(_ token: RequestToken, _ outcome: RenditionOutcome) {
        guard let id = active[token] else { return }
        switch outcome {
        case let .image(image, degraded):
            store(image, for: id)
            phases[id] = degraded ? .preview : .localFinal
            unavailableIDs.removeAll { $0 == id }
            if !degraded { finish(token, id) }
        case .unavailable, .failed:
            finish(token, id)
            if phase(for: id) == .preview, cache.contains(id) {
                // A local interim image exists; only the higher-quality attempt failed.
                return
            }
            if case .unavailable = outcome {
                phases[id] = .unavailable
            } else {
                phases[id] = .failed
            }
            if !unavailableIDs.contains(id) { unavailableIDs.append(id) }
        case .cancelled:
            finish(token, id)
            if phase(for: id) == .requesting { phases[id] = nil }
        }
    }

    private func finish(_ token: RequestToken, _ id: AssetID) {
        active[token] = nil
        if tokens[id] == token { tokens[id] = nil }
        pump()
    }

    private func store(_ image: DecodedImage, for id: AssetID) {
        // Visible thumbnails are evicted only after every hidden one (S07-A06).
        for evicted in cache.insert(image, for: id, protecting: Set(visible.keys)) where tokens[evicted] == nil {
            phases[evicted] = nil
        }
    }

    // MARK: Preheat

    private func updatePreheat(force: Bool) {
        let count = assets.count
        let indices = visible.values.map(\.index).filter { $0 >= 0 }
        guard sourceActive, count > 0, let lower = indices.min(), let upper = indices.max() else { return }
        let range = PreheatWindow.range(visible: lower...upper, count: count, maxExtra: limits.maxPreheatExtra)
        // Recompute only after the window moves a quarter viewport, so scrolling does not resolve
        // identifiers per appearing cell. Until then a newly visible item may stay preheated; the set
        // stays within the bound and the next recomputation drops it.
        let step = max(1, (upper - lower + 1) / 4)
        if !force, abs(range.lowerBound - preheatRange.lowerBound) < step,
            abs(range.upperBound - preheatRange.upperBound) < step
        {
            return
        }
        preheatRange = range
        let visibleIDs = Set(visible.keys)
        var resolved: [Int: AssetID] = [:]
        for index in range {
            resolved[index] = preheatIndexIDs[index] ?? assets.id(at: index)
        }
        preheatIndexIDs = resolved
        let wanted = Set(resolved.values).subtracting(visibleIDs)
        let start = wanted.subtracting(preheated)
        let stop = preheated.subtracting(wanted)
        guard !start.isEmpty || !stop.isEmpty else { return }
        preheated = wanted
        loader.updatePreheat(start: Array(start), stop: Array(stop), size: thumbnailSize)
    }

    // MARK: List preheat (S07-A57)

    /// Rows of a non-grid list (the queue screen) on screen, by position in `listIDs`.
    private var listVisible: Set<Int> = []
    private var listPreheated: Set<AssetID> = []

    /// A list row appeared: rows near the visible ones are preheated at the thumbnail size, so scrolling back
    /// shows them without waiting; visible rows request through `thumbnailAppeared` first.
    func listRowAppeared(_ position: Int, in listIDs: [AssetID]) {
        listVisible.insert(position)
        updateListPreheat(listIDs)
    }

    func listRowDisappeared(_ position: Int) {
        listVisible.remove(position)
    }

    /// The list closed: its preheating stops, except for what the grid preheats itself.
    func endListPreheat() {
        listVisible = []
        let stop = listPreheated.subtracting(preheated)
        listPreheated = []
        if !stop.isEmpty { loader.updatePreheat(start: [], stop: Array(stop), size: thumbnailSize) }
    }

    private func updateListPreheat(_ listIDs: [AssetID]) {
        guard sourceActive, let lower = listVisible.min(), let upper = listVisible.max() else { return }
        let range = PreheatWindow.range(
            visible: lower...upper, count: listIDs.count, maxExtra: limits.maxListPreheatExtra)
        let wanted = Set(listIDs[range]).subtracting(visible.keys)
        let start = wanted.subtracting(listPreheated).subtracting(preheated)
        let stop = listPreheated.subtracting(wanted).subtracting(preheated)
        listPreheated = wanted
        guard !start.isEmpty || !stop.isEmpty else { return }
        loader.updatePreheat(start: Array(start), stop: Array(stop), size: thumbnailSize)
    }

    // MARK: Lifecycle and memory

    func didBecomeActive() {
        refreshAuthorization()
        requestVisibleAgain()
    }

    /// Background drops decoded thumbnails and outstanding work.
    func didEnterBackground() {
        let unavailable = unavailableIDs
        let failedOrUnavailable = phases.filter { $0.value == .unavailable || $0.value == .failed }
        purgeAllRenditions()
        unavailableIDs = unavailable
        phases = failedOrUnavailable
    }

    func didReceiveMemoryWarning() {
        for id in cache.removeAll(keeping: Set(visible.keys)) where tokens[id] == nil {
            phases[id] = nil
        }
        if !preheated.isEmpty {
            loader.stopAllPreheating()
            preheated = []
            listPreheated = []
            preheatRange = 0..<0
            preheatIndexIDs = [:]
        }
    }
}
