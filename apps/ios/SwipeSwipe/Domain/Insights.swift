import Foundation

// S05 domain: scope, largest-first arrangement, byte estimates, review progress, Review again and
// deletion totals. Values only: no Photos objects, no image data.

/// Which authorized photos the app browses (S05-A01, P11).
enum LibraryScope: Equatable, Hashable, Sendable {
    case all
    /// The newest `n` photos by creation date, taken before display sorting. `n` is positive.
    case latest(Int)

    /// A stored value: `nil`, zero, negative or unrepresentable values mean all photos.
    init(storedN: Int64?) {
        if let storedN, storedN > 0, let count = Int(exactly: storedN) {
            self = .latest(count)
        } else {
            self = .all
        }
    }

    var storedN: Int64? {
        switch self {
        case .all: return nil
        case let .latest(count): return Int64(exactly: count)
        }
    }

    /// Parses what the user typed: ASCII digits only (surrounding spaces ignored), a positive value
    /// that fits `Int`. Anything else is `nil`, so the caller keeps the earlier setting.
    static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({ ("0"..."9").contains($0) }),
            let value = Int(trimmed), value > 0
        else { return nil }
        return value
    }

    /// How many photos this scope shows out of `available`: never more than exist.
    func effectiveCount(available: Int) -> Int {
        switch self {
        case .all: return available
        case let .latest(count): return min(count, max(0, available))
        }
    }
}

/// One photo's size, as far as Photos metadata tells it (S05-A02). Absence from a size map means the
/// estimate was not read yet; both cases sort last and count as unknown.
enum ByteEstimate: Equatable, Hashable, Sendable {
    /// Bytes of the primary still resource as Photos reports them. An estimate, not freed space.
    case known(Int64)
    /// Photos did not report a size for the primary still.
    case unknown

    var bytes: Int64? {
        if case let .known(value) = self { return value }
        return nil
    }
}

/// Scope then display order (S05-A01, S05-A02). Pure: the adapter runs it off the main actor.
enum LibraryArrangement {
    /// The photos inside `scope`, in their original order. Latest N takes the newest N by creation
    /// date (unknown dates count as oldest, identifiers break ties) before any display sort.
    static func scoped(_ entries: [AssetEntry], scope: LibraryScope) -> [AssetEntry] {
        switch scope {
        case .all:
            return entries
        case let .latest(count):
            guard count < entries.count else { return entries }
            return Array(AssetOrdering.sorted(entries, by: .newestFirst).prefix(max(0, count)))
        }
    }

    /// The displayed list: the scope first, then the order.
    static func arrange(
        _ entries: [AssetEntry], order: DisplayOrder, scope: LibraryScope, sizes: [AssetID: ByteEstimate]
    ) -> [AssetEntry] {
        let inScope = scoped(entries, scope: scope)
        switch order {
        case .newestFirst, .oldestFirst:
            return AssetOrdering.sorted(inScope, by: order)
        case .largestFirst:
            return largestFirst(inScope, sizes: sizes)
        }
    }

    /// Known estimates descending, unknown or unread last; then newest known date, unknown dates
    /// last; then identifier ascending. Keys are read once, so the sort does no lookups.
    static func largestFirst(_ entries: [AssetEntry], sizes: [AssetID: ByteEstimate]) -> [AssetEntry] {
        let keyed = entries.map { entry in (entry, sizes[entry.id]?.bytes ?? -1) }
        return keyed.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return AssetOrdering.precedes(lhs.0, rhs.0, order: .newestFirst)
        }.map(\.0)
    }
}

/// Reading byte estimates without scanning the whole library (S05-A02, docs/ARCHITECTURE.md): only
/// in-scope photos whose estimate is not known yet, in cancellable batches of 128.
enum SizeScan {
    static let batchSize = 128

    /// The in-scope identifiers still without an estimate, in the given order.
    static func missing(in scoped: [AssetEntry], sizes: [AssetID: ByteEstimate]) -> [AssetID] {
        scoped.compactMap { sizes[$0.id] == nil ? $0.id : nil }
    }

    /// Splits identifiers into batches of at most `batchSize`.
    static func batches(_ ids: [AssetID], size: Int = batchSize) -> [ArraySlice<AssetID>] {
        let step = max(1, size)
        return stride(from: 0, to: ids.count, by: step).map { ids[$0..<min($0 + step, ids.count)] }
    }

    /// External changes make the affected estimates stale (S05-A05). `nil` means every estimate is.
    static func invalidate(_ sizes: inout [AssetID: ByteEstimate], _ invalidated: Set<AssetID>?) {
        guard let invalidated else {
            sizes = [:]
            return
        }
        for id in invalidated { sizes[id] = nil }
    }
}

/// What the viewer learned about a photo's local image (independent of grid thumbnails).
/// Absence means never requested: residency unknown, so "not verified" (S05-A03).
enum Residency: Equatable, Sendable {
    /// The viewer received a final local image.
    case local
    /// Photos reported the viewer image is not on this device.
    case unavailable
}

/// Review progress for the current scope (S05-A03). Each photo counts in exactly one of queued,
/// reviewed, unavailable or remaining.
struct ReviewProgress: Equatable, Sendable {
    /// Photos in the current scope.
    var inScope = 0
    /// Authorized photos before the scope.
    var available = 0
    /// Reviewed and not queued.
    var reviewed = 0
    /// Queued for deletion (also reviewed).
    var queued = 0
    /// Unreviewed, not queued, and the viewer found the image is not on this device.
    var unavailable = 0
    /// Unreviewed, not queued and not known unavailable. Includes `unverified`.
    var remaining = 0
    /// Part of `remaining` whose local image was never confirmed.
    var unverified = 0

    static func compute(
        assets: any AssetList, available: Int, reviewed: Set<AssetID>, queued: Set<AssetID>,
        residency: [AssetID: Residency]
    ) -> ReviewProgress {
        var progress = ReviewProgress(inScope: assets.count, available: max(available, assets.count))
        for index in 0..<assets.count {
            let id = assets.id(at: index)
            if queued.contains(id) {
                progress.queued += 1
            } else if reviewed.contains(id) {
                progress.reviewed += 1
            } else if residency[id] == .unavailable {
                progress.unavailable += 1
            } else {
                progress.remaining += 1
                if residency[id] != .local { progress.unverified += 1 }
            }
        }
        return progress
    }
}

/// One Review again pass (S05-A04, D05, docs/PRODUCT.md §3): the reviewed photos in the displayed
/// order, frozen on entry. Each is visited once; the pass is discarded when the viewer closes.
/// Queued photos are left out: the queue screen edits them.
struct ReviewAgainPass: Equatable {
    let order: [AssetID]
    private let positions: [AssetID: Int]
    private(set) var consumed: Set<AssetID> = []

    init(assets: any AssetList, reviewed: Set<AssetID>, queued: Set<AssetID>) {
        var order: [AssetID] = []
        for index in 0..<assets.count {
            let id = assets.id(at: index)
            if reviewed.contains(id), !queued.contains(id) { order.append(id) }
        }
        self.order = order
        var positions: [AssetID: Int] = [:]
        for (index, id) in order.enumerated() { positions[id] = index }
        self.positions = positions
    }

    func contains(_ id: AssetID) -> Bool { positions[id] != nil }

    mutating func consume(_ id: AssetID) {
        if positions[id] != nil { consumed.insert(id) }
    }

    /// Photos of this pass not visited yet and still shown and not queued.
    func remaining(in assets: any AssetList, queued: Set<AssetID>) -> [AssetID] {
        order.filter { !consumed.contains($0) && !queued.contains($0) && assets.index(of: $0) != nil }
    }

    /// The next photo to visit after `id`: the first unvisited one after it, else the first unvisited
    /// one before it (skipped by moving ahead), else `nil` when the pass is done.
    func next(after id: AssetID, in assets: any AssetList, queued: Set<AssetID>) -> AssetID? {
        let candidates = remaining(in: assets, queued: queued)
        guard !candidates.isEmpty else { return nil }
        if let position = positions[id] {
            return candidates.first { (positions[$0] ?? 0) > position } ?? candidates.first
        }
        if let current = assets.index(of: id) {
            return candidates.first { (assets.index(of: $0) ?? 0) > current } ?? candidates.first
        }
        return candidates.first
    }
}

/// Historical totals of deletions Photos confirmed (S05-A03, S05-A06). Independent of scope and order.
struct DeletionTotals: Equatable, Sendable {
    var deletedCount = 0
    /// Sum of the snapshotted primary still estimates that were known.
    var knownBytes: Int64 = 0
    /// How many confirmed deletions had a known estimate.
    var knownSizeCount = 0

    /// Deletions whose size is not known, including every deletion recorded before S05.
    var unknownSizeCount: Int { max(0, deletedCount - knownSizeCount) }
}

/// Byte estimates as text, for example "2.4 MB" (locale aware, decimal file units).
enum ByteText {
    static func text(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return formatter.string(fromByteCount: max(0, bytes))
    }
}

/// Header counts (S07-A09): grouped digits ("23,117") or, when the header is tight, locale-aware compact
/// notation ("23K"). The exact count is always in the control's VoiceOver label.
enum HeaderCount {
    static func text(_ count: Int, compact: Bool, locale: Locale) -> String {
        let value = max(0, count)
        if compact, value >= 1_000 {
            return value.formatted(.number.notation(.compactName).locale(locale))
        }
        return value.formatted(.number.locale(locale))
    }
}
