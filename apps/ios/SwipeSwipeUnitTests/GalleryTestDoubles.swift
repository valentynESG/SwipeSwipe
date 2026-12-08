import UIKit
import XCTest

@testable import SwipeSwipe

/// Synthetic doubles for S01 unit cases. No Photos, no UI, no store on disk.
@MainActor
final class FakeAuthorizer: PhotoAuthorizing {
    var status: PhotoAuthorization
    var grant: PhotoAuthorization
    private(set) var requestCount = 0

    init(status: PhotoAuthorization, grant: PhotoAuthorization = .authorized) {
        self.status = status
        self.grant = grant
    }

    func currentStatus() -> PhotoAuthorization { status }

    func requestReadWrite() async -> PhotoAuthorization {
        requestCount += 1
        await Task.yield()
        status = grant
        return grant
    }
}

@MainActor
final class FakeSource: AssetSource {
    private(set) var activations = 0
    private(set) var deactivations = 0
    private(set) var sink: (@Sendable (LibrarySnapshot) -> Void)?
    private(set) var orders: [DisplayOrder] = []
    private(set) var scopes: [LibraryScope] = []

    func activate(order: DisplayOrder, scope: LibraryScope, _ sink: @escaping @Sendable (LibrarySnapshot) -> Void) {
        activations += 1
        orders.append(order)
        scopes.append(scope)
        self.sink = sink
    }

    func setOrder(_ order: DisplayOrder) { orders.append(order) }
    func setScope(_ scope: LibraryScope) { scopes.append(scope) }
    private(set) var presentations: [GalleryPresentation] = []
    func setPresentation(_ presentation: GalleryPresentation) { presentations.append(presentation) }

    func deactivate() {
        deactivations += 1
        sink = nil
    }
}

@MainActor
final class FakeLoader: RenditionLoader {
    struct Request: Equatable {
        let token: RequestToken
        let id: AssetID
        let size: PixelSize
    }

    private(set) var requests: [Request] = []
    private(set) var viewerRequests: [Request] = []
    private(set) var cancelled: [RequestToken] = []
    private(set) var preheatStarted: [AssetID] = []
    private(set) var preheatStopped: [AssetID] = []
    private(set) var preheatSizes: Set<PixelSize> = []
    private(set) var stopAllCount = 0

    func requestThumbnail(
        _ token: RequestToken, for id: AssetID, size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        requests.append(Request(token: token, id: id, size: size))
    }

    func requestViewerImage(
        _ token: RequestToken, for id: AssetID, size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    ) {
        viewerRequests.append(Request(token: token, id: id, size: size))
    }

    func cancel(_ token: RequestToken) { cancelled.append(token) }

    func updatePreheat(start: [AssetID], stop: [AssetID], size: PixelSize) {
        preheatStarted += start
        preheatStopped += stop
        preheatSizes.insert(size)
    }

    func stopAllPreheating() { stopAllCount += 1 }

    func token(for id: AssetID) -> RequestToken? { requests.last(where: { $0.id == id })?.token }
    func viewerToken(for id: AssetID) -> RequestToken? { viewerRequests.last(where: { $0.id == id })?.token }
    func requestCount(for id: AssetID) -> Int { requests.filter { $0.id == id }.count }
}

@MainActor
final class FakeSystem: SystemAccessActions {
    private(set) var settingsOpened = 0
    private(set) var pickerPresented = 0

    func openSettings() { settingsOpened += 1 }
    func presentLimitedLibraryPicker() { pickerPresented += 1 }
}

/// Counts identifier lookups so tests can prove the list is resolved lazily.
final class CountingAssetList: AssetList, @unchecked Sendable {
    let total: Int
    private let lock = NSLock()
    private var lookups = 0

    init(count: Int) { total = count }

    var count: Int { total }
    var lookupCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return lookups
    }

    func id(at index: Int) -> AssetID {
        lock.lock()
        lookups += 1
        lock.unlock()
        return index >= 0 && index < total ? GalleryFixture.id(index) : AssetID(rawValue: "")
    }
}

struct StaticAssetList: AssetList {
    let ids: [AssetID]
    var count: Int { ids.count }
    func id(at index: Int) -> AssetID { ids.indices.contains(index) ? ids[index] : AssetID(rawValue: "") }
}

@MainActor
struct GalleryFixture {
    let authorizer: FakeAuthorizer
    let source = FakeSource()
    let loader = FakeLoader()
    let system = FakeSystem()
    let store: GalleryStore

    init(
        status: PhotoAuthorization, grant: PhotoAuthorization = .authorized, limits: GalleryStore.Limits = .init(),
        sort: DisplayOrder = .fallback, preferences: LocalStateStore? = nil
    ) {
        authorizer = FakeAuthorizer(status: status, grant: grant)
        store = GalleryStore(
            authorizer: authorizer, source: source, loader: loader, system: system, limits: limits, sort: sort,
            preferences: preferences)
    }

    nonisolated static func id(_ index: Int) -> AssetID { AssetID(rawValue: "synthetic-\(index)") }
    nonisolated static func ids(_ count: Int) -> [AssetID] { (0..<count).map { id($0) } }

    static func image(side: Int = 10) -> DecodedImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        return DecodedImage(image: image)
    }

    /// Starts the store with browsing access and applies a first snapshot of `count` items.
    @discardableResult
    func startBrowsing(count: Int) -> [AssetID] {
        store.start()
        let ids = Self.ids(count)
        store.apply(LibrarySnapshot(generation: 1, assets: StaticAssetList(ids: ids), invalidated: []))
        return ids
    }

    func show(_ ids: [AssetID], from start: Int = 0) {
        for (offset, id) in ids.enumerated() {
            store.thumbnailAppeared(id, at: start + offset)
        }
    }

    func deliver(_ id: AssetID, _ outcome: RenditionOutcome, file: StaticString = #filePath, line: UInt = #line) {
        guard let token = loader.token(for: id) else {
            XCTFail("no request for \(id.rawValue)", file: file, line: line)
            return
        }
        store.receive(token, outcome)
    }
}

/// An in-memory local store that records writes. Holds identifiers and settings only.
@MainActor
final class FakeLocalState: LocalStateStore {
    var state: LocalState
    private(set) var sortWrites: [DisplayOrder] = []
    private(set) var resumeWrites: [AssetID?] = []
    private(set) var scopeWrites: [LibraryScope] = []
    private(set) var flushes = 0

    init(_ state: LocalState = LocalState()) { self.state = state }

    func load() -> LocalState { state }
    func save(sort: DisplayOrder) {
        sortWrites.append(sort)
        state.sort = sort
    }
    func save(resumeID: AssetID?) {
        resumeWrites.append(resumeID)
        state.resumeID = resumeID
    }
    func save(scope: LibraryScope) {
        scopeWrites.append(scope)
        state.scope = scope
    }
    private(set) var presentationWrites: [GalleryPresentation] = []
    func save(presentation: GalleryPresentation) {
        presentationWrites.append(presentation)
        state.presentation = presentation
    }
    func flush() { flushes += 1 }
}

/// A manual clock: scheduled actions run only when the test advances time.
@MainActor
final class ManualClock: ViewerClock {
    private(set) var now: TimeInterval = 1000
    private var pending: [(at: TimeInterval, action: @MainActor () -> Void)] = []

    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        pending.append((now + max(0, delay), action))
    }

    func advance(by seconds: TimeInterval) {
        now += seconds
        while let next = pending.enumerated().filter({ $0.element.at <= now }).min(by: { $0.element.at < $1.element.at }) {
            pending.remove(at: next.offset)
            next.element.action()
        }
    }
}

/// A gallery plus viewer over synthetic dated entries, newest first by default.
@MainActor
struct ViewerFixture {
    let gallery: GalleryFixture
    let viewer: ViewerStore
    let state: FakeLocalState
    let clock = ManualClock()
    private(set) var entries: [AssetEntry]
    private(set) var generation = 0

    var store: GalleryStore { gallery.store }
    var loader: FakeLoader { gallery.loader }

    /// Neighbor previews (S07-A21) are off unless a test asks for them, so request counts stay exact.
    init(
        status: PhotoAuthorization = .authorized, entries: [AssetEntry], saved: LocalState = LocalState(),
        neighborPreviewRadius: Int = 0
    ) {
        state = FakeLocalState(saved)
        gallery = GalleryFixture(status: status, sort: saved.sort, preferences: state)
        var limits = ViewerStore.Limits()
        limits.neighborPreviewRadius = neighborPreviewRadius
        viewer = ViewerStore(
            gallery: gallery.store, loader: gallery.loader, state: state, resumeID: saved.resumeID, clock: clock,
            limits: limits)
        self.entries = entries
    }

    /// Dated entries `synthetic-0...` with descending days, so newest first equals index order.
    nonisolated static func dated(_ count: Int) -> [AssetEntry] {
        let base = Date(timeIntervalSince1970: 1_796_040_000)
        return (0..<count).map {
            AssetEntry(id: GalleryFixture.id($0), date: base.addingTimeInterval(-Double($0) * 86_400))
        }
    }

    /// Starts browsing and publishes generation 1 in the store's current order.
    mutating func start() {
        store.start()
        publish(invalidated: [])
    }

    /// Publishes the next generation in the store's scope and `order` (default: the store's sort),
    /// arranged like the adapter does (S05).
    mutating func publish(
        invalidated: Set<AssetID>?, order: DisplayOrder? = nil, sizes: [AssetID: ByteEstimate] = [:],
        rearranged: Bool = false
    ) {
        generation += 1
        let order = order ?? store.sort
        let arranged = LibraryArrangement.arrange(entries, order: order, scope: store.scope, sizes: sizes)
        var snapshot = LibrarySnapshot(
            generation: generation, assets: OrderedAssetList(arranged), invalidated: invalidated, order: order)
        snapshot.scope = store.scope
        snapshot.availableCount = entries.count
        snapshot.sizes = sizes
        snapshot.isRearrangement = rearranged
        store.apply(snapshot)
    }

    mutating func replaceEntries(_ newEntries: [AssetEntry], invalidated: Set<AssetID>?) {
        entries = newEntries
        publish(invalidated: invalidated)
    }

    func deliverViewer(_ id: AssetID, _ outcome: RenditionOutcome, file: StaticString = #filePath, line: UInt = #line) {
        guard let token = loader.viewerToken(for: id) else {
            XCTFail("no viewer request for \(id.rawValue)", file: file, line: line)
            return
        }
        viewer.receiveViewer(token, outcome)
    }
}
