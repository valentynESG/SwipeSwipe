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
        case .smallestFirst:
            return smallestFirst(inScope, sizes: sizes)
        }
    }

    /// Known estimates ascending, unknown or unread last (S07-A40); the same stable tie-breaks as
    /// `largestFirst`: newest known date, unknown dates last, then identifier ascending.
    static func smallestFirst(_ entries: [AssetEntry], sizes: [AssetID: ByteEstimate]) -> [AssetEntry] {
        let keyed = entries.map { entry in (entry, sizes[entry.id]?.bytes ?? Int64.max) }
        return keyed.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return AssetOrdering.precedes(lhs.0, rhs.0, order: .newestFirst)
        }.map(\.0)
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
    /// A file size in decimal units (as Files shows them) with the locale's digits and the language's unit
    /// names (S07-A60): "0 KB" with nothing (S07-A51), "1 KB" for anything under a kilobyte, then KB without
    /// decimals, MB with one and GB or TB with two, trailing zeros dropped.
    static func text(_ bytes: Int64, locale: Locale = AppLanguage.currentLocale) -> String {
        let value = max(0, bytes)
        let units = unitNames(AppLanguage(code: locale.language.languageCode?.identifier))
        let steps: [(divisor: Double, digits: Int)] = [(1e3, 0), (1e6, 1), (1e9, 2), (1e12, 2)]
        var index = 0
        while index < steps.count - 1, Double(value) >= steps[index + 1].divisor * 0.9995 { index += 1 }
        var amount = Double(value) / steps[index].divisor
        if index == 0, value > 0 { amount = max(1, amount.rounded()) }
        let number = amount.formatted(.number.precision(.fractionLength(0...steps[index].digits)).locale(locale))
        return number + "\u{00A0}" + units[index]
    }

    private static func unitNames(_ language: AppLanguage) -> [String] {
        switch language {
        case .english: return ["KB", "MB", "GB", "TB"]
        case .ukrainian: return ["КБ", "МБ", "ГБ", "ТБ"]
        }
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
