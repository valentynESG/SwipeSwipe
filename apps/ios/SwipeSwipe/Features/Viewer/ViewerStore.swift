import UIKit

/// Main-actor owner of the route, the selected photo, filmstrip scrubbing, the single viewer image
/// request and resume (S02). It reads assets and thumbnails from `GalleryStore` and never mutates Photos:
/// none of its ports has a mutating call.
@MainActor
final class ViewerStore: ObservableObject {
    enum Route: Equatable {
        case grid
        case viewer
    }

    struct Limits {
        /// Scrub previews issue at most this many image requests per second (docs/ARCHITECTURE.md).
        var scrubRequestsPerSecond: Double = 10
        /// Resume writes are debounced; background flushes them.
        var resumeDebounce: TimeInterval = 0.25
        /// The longest side of a viewer request, in pixels.
        var maxViewerPixels = 4096
        /// Photos prefetched on each side of the shown one as previews (S07-A21); 0 turns it off.
        var neighborPreviewRadius = 1
        /// The longest side of a neighbor preview, in pixels.
        var maxPreviewPixels = 1024
    }

    /// An active filmstrip press. Positions are in item units; the highlight follows identity.
    struct Scrub: Equatable {
        let initialID: AssetID
        var highlightedID: AssetID
        /// Continuous position used to lay out the strip while the finger moves.
        var position: Double
        fileprivate var anchorPosition: Double
        fileprivate var anchorOffset: Double
        fileprivate var lastOffset: Double
    }

    @Published private(set) var route: Route = .grid
    @Published private(set) var selectedID: AssetID?
    @Published private(set) var scrub: Scrub?
    /// The gesture guide is open (S07-A14): the filmstrip neither selects nor scrubs.
    var inputBlocked = false
    /// The decoded viewer image and the asset it belongs to.
    @Published private(set) var viewerImage: (id: AssetID, image: UIImage)?
    @Published private(set) var viewerPhase: RenditionPhase = .unknown
    /// What viewer requests learned about local images, in memory only (S05-A03). Thumbnails do not
    /// count: a cached thumbnail does not prove the photo is on this device.
    @Published private(set) var residency: [AssetID: Residency] = [:]

    /// Called after the viewer closes, whatever closed it.
    var onClosed: (() -> Void)?
    /// Called after every applied library snapshot, once the selection is settled.
    /// After each library change, with the invalidated IDs (`nil` for an unknown change).
    var onLibraryChanged: ((Set<AssetID>?) -> Void)?

    let gallery: GalleryStore
    /// The offline loader, shared with the queue screen's preview (S07-A28).
    let loader: RenditionLoader
    private let state: LocalStateStore?
    private let clock: ViewerClock
    private let limits: Limits

    private var viewerPixelSize = PixelSize(width: 1170, height: 2532)
    private var nextToken: UInt64 = 0
    private var activeRequest: (token: RequestToken, id: AssetID)?
    /// Neighbor previews (S07-A21): requests and images, only for the window around the shown photo.
    private var neighborRequests: [AssetID: RequestToken] = [:]
    private(set) var neighborPreviews: [AssetID: UIImage] = [:]
    private var lastScrubRequestAt: TimeInterval = -.infinity
    private var trailingScheduled = false

    /// The stored resume ID, decided once at the first browsing snapshot of this process (S02-A04).
    private var pendingResume: AssetID?
    private var resumeDecided = false
    private var resumeWriteSerial = 0
    private var unsavedResume: AssetID??

    init(
        gallery: GalleryStore,
        loader: RenditionLoader,
        state: LocalStateStore?,
        resumeID: AssetID?,
        clock: ViewerClock? = nil,
        limits: Limits = Limits()
    ) {
        self.gallery = gallery
        self.loader = loader
        self.state = state
        self.clock = clock ?? SystemViewerClock()
        self.limits = limits
        self.pendingResume = resumeID
        gallery.snapshotApplied = { [weak self] previous, snapshot in
            self?.libraryChanged(previous: previous, invalidated: snapshot.invalidated)
        }
        gallery.libraryRevoked = { [weak self] in self?.libraryRevoked() }
    }

    // MARK: Derived state

    /// The photo on screen: the scrub highlight while pressing, otherwise the selection.
    var shownID: AssetID? { scrub?.highlightedID ?? selectedID }

    var shownIndex: Int? { shownID.flatMap { gallery.assets.index(of: $0) } }

    /// The filmstrip's continuous center position.
    var stripPosition: Double {
        if let scrub { return scrub.position }
        return Double(shownIndex ?? 0)
    }

    var shownDateText: String? {
        guard let index = shownIndex else { return nil }
        return ViewerDate.text(for: gallery.assets.date(at: index))
    }

    /// The best local image for the shown photo: the viewer rendition, else its grid thumbnail.
    var shownImage: UIImage? {
        guard let id = shownID else { return nil }
        if let viewerImage, viewerImage.id == id { return viewerImage.image }
        return gallery.image(for: id)
    }

    var activeViewerRequestID: AssetID? { activeRequest?.id }

    // MARK: Opening and closing (S02-A01)

    func configureViewer(pixelSize: PixelSize) {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        let longest = max(pixelSize.width, pixelSize.height)
        let factor = min(2, Double(limits.maxViewerPixels) / Double(longest))
        let target = PixelSize(
            width: Int((Double(pixelSize.width) * factor).rounded()),
            height: Int((Double(pixelSize.height) * factor).rounded()))
        guard target != viewerPixelSize else { return }
        viewerPixelSize = target
        clearNeighbors()
        if route == .viewer, scrub == nil, let id = selectedID { requestViewerImage(for: id) }
    }

    func open(_ id: AssetID) {
        guard gallery.assets.index(of: id) != nil else { return }
        resumeDecided = true
        pendingResume = nil
        route = .viewer
        select(id)
    }

    func close() {
        cancelScrub()
        cancelViewerRequest()
        clearNeighbors()
        viewerImage = nil
        viewerPhase = .unknown
        route = .grid
        if let selectedID { gallery.scroll(to: selectedID) }
        onClosed?()
    }

    private func select(_ id: AssetID) {
        selectedID = id
        scheduleResumeWrite(id)
        ensureViewerImage(for: id)
    }

    /// Requests `id` unless its final image is shown or its request is already running.
    private func ensureViewerImage(for id: AssetID) {
        if activeRequest?.id == id { return }
        if viewerImage?.id == id, viewerPhase == .localFinal { return }
        requestViewerImage(for: id)
    }

    /// A filmstrip tap without dragging selects the item under the finger.
    func selectFromFilmstrip(_ id: AssetID) {
        guard !inputBlocked else { return }
        show(id)
    }

    /// Moves the open viewer to `id`, for example after a review action (S03).
    func show(_ id: AssetID) {
        guard route == .viewer, scrub == nil, gallery.assets.index(of: id) != nil else { return }
        select(id)
    }

    // MARK: Filmstrip scrubbing (S02-A02)

    func beginScrub() {
        guard !inputBlocked, route == .viewer, scrub == nil, let selectedID, let index = gallery.assets.index(of: selectedID) else {
            return
        }
        scrub = Scrub(
            initialID: selectedID, highlightedID: selectedID, position: Double(index),
            anchorPosition: Double(index), anchorOffset: 0, lastOffset: 0)
    }

    /// `itemOffset` is the finger's total movement since the press began, in items.
    func moveScrub(itemOffset: Double) {
        guard var current = scrub else { return }
        let count = gallery.assets.count
        guard count > 0 else { return }
        let position = min(max(current.anchorPosition + itemOffset - current.anchorOffset, 0), Double(count - 1))
        current.position = position
        current.lastOffset = itemOffset
        let id = gallery.assets.id(at: FilmstripMath.clampedIndex(position, count: count))
        let changed = id != current.highlightedID
        current.highlightedID = id
        scrub = current
        if changed { requestScrubPreview() }
    }

    /// The finger lifted: the highlighted photo becomes the selection, without throttling.
    func endScrub() {
        guard let current = scrub else { return }
        scrub = nil
        select(current.highlightedID)
    }

    /// The system cancelled the press: the initial selection comes back.
    func cancelScrub() {
        guard scrub != nil else { return }
        scrub = nil
        if route == .viewer, let selectedID { ensureViewerImage(for: selectedID) }
    }

    private func requestScrubPreview() {
        let interval = 1 / limits.scrubRequestsPerSecond
        let now = clock.now
        if now - lastScrubRequestAt >= interval {
            lastScrubRequestAt = now
            if let id = scrub?.highlightedID { requestViewerImage(for: id) }
            return
        }
        guard !trailingScheduled else { return }
        trailingScheduled = true
        clock.schedule(after: lastScrubRequestAt + interval - now) { [weak self] in
            guard let self else { return }
            self.trailingScheduled = false
            guard let id = self.scrub?.highlightedID, self.activeRequest?.id != id, self.viewerImage?.id != id else {
                return
            }
            self.lastScrubRequestAt = self.clock.now
            self.requestViewerImage(for: id)
        }
    }

    // MARK: Viewer image (one request at a time; S02-A04 late callbacks)

    private func requestViewerImage(for id: AssetID) {
        cancelViewerRequest()
        if viewerImage?.id != id {
            // The prefetched preview shows at once and is upgraded in place (S07-A21); else the thumbnail.
            if let preview = neighborPreviews[id] {
                viewerImage = (id, preview)
            } else {
                viewerImage = nil
            }
        }
        viewerPhase = .requesting
        nextToken += 1
        // The high bit keeps viewer tokens distinct from the gallery's thumbnail tokens.
        let token = RequestToken(rawValue: (1 << 63) | nextToken)
        activeRequest = (token, id)
        loader.requestViewerImage(token, for: id, size: viewerPixelSize) { [weak self] token, outcome in
            Task { @MainActor [weak self] in
                self?.receiveViewer(token, outcome)
            }
        }
    }

    private func cancelViewerRequest() {
        guard let request = activeRequest else { return }
        activeRequest = nil
        loader.cancel(request.token)
    }

    /// Only the current request's callbacks may change the viewer image.
    func receiveViewer(_ token: RequestToken, _ outcome: RenditionOutcome) {
        guard let request = activeRequest, request.token == token else { return }
        switch outcome {
        case let .image(image, degraded):
            // A smaller first delivery never replaces the sharper preview already shown.
            if degraded, let shown = viewerImage, shown.id == request.id,
                Self.pixelArea(shown.image) >= Self.pixelArea(image.image)
            {
                viewerPhase = .preview
                return
            }
            viewerImage = (request.id, image.image)
            viewerPhase = degraded ? .preview : .localFinal
            if !degraded {
                activeRequest = nil
                residency[request.id] = .local
                neighborPreviews[request.id] = nil
                prefetchNeighbors(around: request.id)
            }
        case .unavailable:
            activeRequest = nil
            if viewerPhase != .preview { viewerPhase = .unavailable }
            residency[request.id] = .unavailable
        case .failed:
            activeRequest = nil
            if viewerPhase != .preview { viewerPhase = .failed }
        case .cancelled:
            activeRequest = nil
        }
    }

    // MARK: Neighbor previews (S07-A21)

    private static func pixelArea(_ image: UIImage) -> CGFloat {
        image.size.width * image.scale * image.size.height * image.scale
    }

    /// The previews for the photo before and after `id`, once its own image is final. Offline like
    /// every request; anything outside the window is cancelled or dropped.
    private func prefetchNeighbors(around id: AssetID) {
        let radius = limits.neighborPreviewRadius
        guard radius > 0, route == .viewer, scrub == nil, selectedID == id,
            let index = gallery.assets.index(of: id)
        else { return }
        let assets = gallery.assets
        let window = Set(
            (max(0, index - radius)...min(assets.count - 1, index + radius)).map { assets.id(at: $0) }
        ).subtracting([id])
        trimNeighbors(keeping: window)
        let longest = max(viewerPixelSize.width, viewerPixelSize.height)
        guard longest > 0 else { return }
        let factor = min(1, Double(limits.maxPreviewPixels) / Double(longest))
        let size = PixelSize(
            width: max(1, Int((Double(viewerPixelSize.width) * factor).rounded())),
            height: max(1, Int((Double(viewerPixelSize.height) * factor).rounded())))
        for neighbor in window where neighborPreviews[neighbor] == nil && neighborRequests[neighbor] == nil {
            nextToken += 1
            let token = RequestToken(rawValue: (1 << 63) | nextToken)
            neighborRequests[neighbor] = token
            loader.requestViewerImage(token, for: neighbor, size: size) { [weak self] token, outcome in
                Task { @MainActor [weak self] in
                    self?.receiveNeighbor(token, neighbor, outcome)
                }
            }
        }
    }

    /// Only the window's current requests may store a preview; others are discarded.
    func receiveNeighbor(_ token: RequestToken, _ id: AssetID, _ outcome: RenditionOutcome) {
        guard neighborRequests[id] == token else { return }
        switch outcome {
        case let .image(image, degraded):
            neighborPreviews[id] = image.image
            if !degraded { neighborRequests[id] = nil }
            // Selected while its preview was on the way: show it until the full image arrives.
            if selectedID == id, activeRequest?.id == id, viewerImage?.id != id {
                viewerImage = (id, image.image)
            }
        case .unavailable, .failed, .cancelled:
            neighborRequests[id] = nil
        }
    }

    private func trimNeighbors(keeping window: Set<AssetID>) {
        for (id, token) in neighborRequests where !window.contains(id) {
            neighborRequests[id] = nil
            loader.cancel(token)
        }
        for id in neighborPreviews.keys where !window.contains(id) {
            neighborPreviews[id] = nil
        }
    }

    private func clearNeighbors() { trimNeighbors(keeping: []) }

    // MARK: Library changes and resume (S02-A04)

    private func libraryChanged(previous: any AssetList, invalidated: Set<AssetID>?) {
        // Edited, removed or revoked photos must be verified again (S05-A05).
        if let invalidated {
            for id in invalidated {
                residency[id] = nil
                neighborPreviews[id] = nil
            }
        } else {
            residency = [:]
            clearNeighbors()
        }
        defer { onLibraryChanged?(invalidated) }
        let assets = gallery.assets
        if !resumeDecided {
            resumeDecided = true
            if let id = pendingResume, assets.index(of: id) != nil {
                route = .viewer
                selectedID = id
                requestViewerImage(for: id)
            }
            pendingResume = nil
            return
        }
        if let current = scrub {
            rebaseScrub(current, previous: previous)
        }
        guard let selectedID, assets.index(of: selectedID) == nil else {
            // An edited or non-incremental change makes the shown rendition stale: load the current version.
            if route == .viewer, let id = shownID, invalidated?.contains(id) ?? true {
                if viewerImage?.id == id { viewerImage = nil }
                requestViewerImage(for: id)
            }
            return
        }
        // The selected photo was removed or left the authorized scope.
        let survivor = previous.index(of: selectedID).flatMap {
            AdjacentSelection.survivor(of: $0, previous: previous, current: assets)
        }
        if let survivor {
            if scrub?.initialID == selectedID, let current = scrub {
                scrub = Scrub(
                    initialID: survivor, highlightedID: current.highlightedID, position: current.position,
                    anchorPosition: current.anchorPosition, anchorOffset: current.anchorOffset,
                    lastOffset: current.lastOffset)
            }
            if route == .viewer {
                select(survivor)
            } else {
                self.selectedID = survivor
            }
        } else {
            scrub = nil
            self.selectedID = nil
            if route == .viewer { close() }
        }
    }

    /// Keeps the highlighted identity across a reorder or change: the strip re-anchors on its new index.
    private func rebaseScrub(_ current: Scrub, previous: any AssetList) {
        let assets = gallery.assets
        guard assets.count > 0 else {
            scrub = nil
            return
        }
        var updated = current
        let fraction = current.position - current.position.rounded()
        if let index = assets.index(of: current.highlightedID) {
            updated.position = Double(index) + fraction
        } else {
            let fallback = FilmstripMath.clampedIndex(current.position, count: assets.count)
            updated.position = Double(fallback)
            updated.highlightedID = assets.id(at: fallback)
        }
        updated.anchorPosition = updated.position
        updated.anchorOffset = current.lastOffset
        scrub = updated
    }

    private func libraryRevoked() {
        scrub = nil
        cancelViewerRequest()
        clearNeighbors()
        viewerImage = nil
        viewerPhase = .unknown
        residency = [:]
        let wasOpen = route == .viewer
        route = .grid
        if wasOpen { onClosed?() }
        onLibraryChanged?(nil)
    }

    private func scheduleResumeWrite(_ id: AssetID?) {
        guard state != nil else { return }
        unsavedResume = .some(id)
        resumeWriteSerial += 1
        let serial = resumeWriteSerial
        clock.schedule(after: limits.resumeDebounce) { [weak self] in
            guard let self, self.resumeWriteSerial == serial else { return }
            self.writeResume()
        }
    }

    private func writeResume() {
        guard let pending = unsavedResume else { return }
        unsavedResume = nil
        state?.save(resumeID: pending)
    }

    // MARK: Lifecycle

    /// Background cancels a press, flushes resume and drops the decoded viewer image.
    func didEnterBackground() {
        cancelScrub()
        writeResume()
        state?.flush()
        cancelViewerRequest()
        clearNeighbors()
        viewerImage = nil
        viewerPhase = .unknown
    }

    func didBecomeActive() {
        if route == .viewer, scrub == nil, let id = selectedID { ensureViewerImage(for: id) }
    }
}

/// Wall-clock time and main-queue scheduling.
@MainActor
final class SystemViewerClock: ViewerClock {
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            if delay > 0 { try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
            action()
        }
    }
}
