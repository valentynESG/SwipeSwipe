import UIKit

/// A Photos local identifier, kept opaque. Never log it (docs/OFFLINE-PRIVACY.md).
struct AssetID: Hashable, Sendable {
    let rawValue: String
}

/// An ordered, immutable view of the authorized image assets.
/// Implementations resolve identifiers lazily, so a 10k library is never materialized.
protocol AssetList: Sendable {
    var count: Int { get }
    /// Valid for `0..<count`; out-of-range indices return an empty identifier.
    func id(at index: Int) -> AssetID
    /// The creation date, or `nil` when unknown or out of range (S02-A01).
    func date(at index: Int) -> Date?
    /// The position of `id`, or `nil` when it is not in this list.
    func index(of id: AssetID) -> Int?
    /// The Photos Favorite flag as last read, `false` when unknown or out of range (S07-A11).
    func isFavorite(at index: Int) -> Bool
}

extension AssetList {
    func date(at index: Int) -> Date? { nil }
    func isFavorite(at index: Int) -> Bool { false }

    /// Linear fallback for small synthetic lists; adapters provide an indexed lookup.
    func index(of id: AssetID) -> Int? {
        (0..<count).first { self.id(at: $0) == id }
    }
}

struct EmptyAssetList: AssetList {
    var count: Int { 0 }
    func id(at index: Int) -> AssetID { AssetID(rawValue: "") }
    func index(of id: AssetID) -> Int? { nil }
}

/// One published state of the authorized image set.
struct LibrarySnapshot: Sendable {
    /// Strictly increasing per activation of the source. A gap means a change was missed.
    let generation: Int
    let assets: any AssetList
    /// Assets removed, revoked or edited since `generation - 1`.
    /// `nil` means the change was not incremental: every cached rendition is suspect.
    let invalidated: Set<AssetID>?
    /// The order `assets` follows (S02-A03, S05-A02).
    var order: DisplayOrder = .fallback
    /// The scope `assets` covers (S05-A01).
    var scope: LibraryScope = .all
    /// Authorized eligible photos before the scope; `nil` means the same as `assets.count`.
    var availableCount: Int?
    /// Byte estimates read so far, only while largest first is shown (S05-A02).
    var sizes: [AssetID: ByteEstimate] = [:]
    /// In-scope photos whose estimate is still being read.
    var sizesPending = 0
    /// The same photos as the previous generation in a new arrangement (order or arriving sizes).
    var isRearrangement = false
    /// The media filter, grouping and group sort `assets` follows (S07-A33).
    var presentation = GalleryPresentation()
    /// Sections of `assets` while grouped; `nil` for a flat list.
    var groups: [AssetGroup]?
    /// By Similarity is comparing screenshots; `assets` is the flat screenshots meanwhile (S07-A35).
    var similarityProgress: SimilarityProgress?
}

struct PixelSize: Hashable, Sendable {
    let width: Int
    let height: Int

    /// Decoded RGBA cost in bytes.
    var byteCost: Int { max(0, width) * max(0, height) * 4 }
}

struct RequestToken: Hashable, Sendable {
    let rawValue: UInt64
}

/// A decoded image handed across threads. UIImage is immutable and thread-safe to read,
/// but the iOS 16 SDK does not mark it Sendable.
struct DecodedImage: @unchecked Sendable {
    let image: UIImage

    var byteCost: Int {
        PixelSize(
            width: Int((image.size.width * image.scale).rounded()),
            height: Int((image.size.height * image.scale).rounded())
        ).byteCost
    }
}

/// The result of one local thumbnail request. Requests never enable network access.
enum RenditionOutcome: Sendable {
    /// `degraded` images are interim; a final callback follows.
    case image(DecodedImage, degraded: Bool)
    /// The rendition is not on this device (for example iCloud only). Nothing is downloaded.
    case unavailable
    /// Unsupported format, missing asset or an error.
    case failed
    case cancelled
}

/// State of the grid thumbnail rendition for one asset (docs/ARCHITECTURE.md).
enum RenditionPhase: Equatable {
    /// Not requested yet: availability is not known.
    case unknown
    case requesting
    /// An interim local image is shown; the final rendition is still pending or could not load.
    case preview
    case localFinal
    case unavailable
    case failed
}

/// Reads and requests Photos authorization.
@MainActor
protocol PhotoAuthorizing: AnyObject {
    func currentStatus() -> PhotoAuthorization
    func requestReadWrite() async -> PhotoAuthorization
}

/// Publishes the authorized image set and its changes.
@MainActor
protocol AssetSource: AnyObject {
    /// Starts observing in `order` and `scope`. Delivers the initial snapshot and every change, on any thread.
    func activate(order: DisplayOrder, scope: LibraryScope, _ sink: @escaping @Sendable (LibrarySnapshot) -> Void)
    /// Publishes the same assets in a new order as the next generation, with nothing invalidated.
    /// Largest first also starts reading byte estimates for in-scope photos (S05-A02).
    func setOrder(_ order: DisplayOrder)
    /// Publishes the photos of a new scope as the next generation (S05-A01).
    func setScope(_ scope: LibraryScope)
    /// Publishes the media filter, grouping and group sort as the next generation (S07-A33). By Similarity
    /// also starts comparing the screenshots not compared yet (S07-A35).
    func setPresentation(_ presentation: GalleryPresentation)
    /// Stops observing and drops the current fetch.
    func deactivate()
}

extension AssetSource {
    /// Sources without screenshot information keep showing every photo, flat.
    func setPresentation(_ presentation: GalleryPresentation) {}

    func activate(order: DisplayOrder, _ sink: @escaping @Sendable (LibrarySnapshot) -> Void) {
        activate(order: order, scope: .all, sink)
    }
}

/// Loads local thumbnails. Implementations must never allow network access, including preheat.
@MainActor
protocol RenditionLoader: AnyObject {
    /// Delivers one or more outcomes for `token`, on any thread: optionally a degraded image, then a final one.
    func requestThumbnail(
        _ token: RequestToken,
        for id: AssetID,
        size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    )
    /// One aspect-fit viewer image, local only: optionally a degraded image, then a final one (S02).
    func requestViewerImage(
        _ token: RequestToken,
        for id: AssetID,
        size: PixelSize,
        deliver: @escaping @Sendable (RequestToken, RenditionOutcome) -> Void
    )
    /// Cancels a thumbnail or viewer request. Tokens are unique across both kinds.
    func cancel(_ token: RequestToken)
    func updatePreheat(start: [AssetID], stop: [AssetID], size: PixelSize)
    func stopAllPreheating()
}

/// System surfaces the app may open on the user's request.
@MainActor
protocol SystemAccessActions: AnyObject {
    func openSettings()
    func presentLimitedLibraryPicker()
}

/// Persisted navigation state: identifiers and preferences only, never image data (S02).
struct LocalState: Equatable, Sendable {
    var sort: DisplayOrder = .fallback
    var resumeID: AssetID?
    var scope: LibraryScope = .all
    /// Media filter, grouping and group sort (S07-A34).
    var presentation = GalleryPresentation()
}

/// The local store for preferences and resume. Writes are serialized by the implementation.
@MainActor
protocol LocalStateStore: AnyObject {
    func load() -> LocalState
    func save(sort: DisplayOrder)
    func save(resumeID: AssetID?)
    func save(scope: LibraryScope)
    /// Media filter, grouping and group sort (S07-A34).
    func save(presentation: GalleryPresentation)
    /// Blocks until every accepted write is saved, for example before the app is suspended.
    func flush()
}

extension LocalStateStore {
    func save(presentation: GalleryPresentation) {}
}

/// Time for throttling and debouncing, injectable in tests.
@MainActor
protocol ViewerClock: AnyObject {
    var now: TimeInterval { get }
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void)
}

/// Where the appearance choices are kept (S07-A01, S07-A25, S07-A27): each color as "RRGGBB", or `nil`
/// when none was chosen; the swipe hint text choice, `nil` when none was made (meaning On).
@MainActor
protocol AppearanceStoring: AnyObject {
    func loadColor(_ role: ColorRole) -> String?
    func saveColor(_ hex: String, for role: ColorRole)
    func loadSwipeHintText() -> Bool?
    func saveSwipeHintText(_ shown: Bool)
}

/// Which first-use hints were dismissed (S07-A14 guide, S07-A15 tap hint). Saved locally.
struct GuideDismissals: Equatable, Sendable {
    var guide = false
    var tapHint = false
}

/// The saved app language code (S07-A60); `nil` until the user chooses.
protocol LanguageStoring: AnyObject {
    func loadLanguage() -> String?
    func saveLanguage(_ code: String)
}

protocol GuideStoring: AnyObject {
    func loadGuideDismissals() -> GuideDismissals
    func saveGuideDismissals(_ dismissals: GuideDismissals)
}
