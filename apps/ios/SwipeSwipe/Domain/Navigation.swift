import CoreGraphics
import Foundation

/// Display order of the gallery, viewer and filmstrip (S02-A03, S05-A02, P09).
enum DisplayOrder: String, CaseIterable, Sendable {
    case newestFirst = "newest"
    case oldestFirst = "oldest"
    /// Known byte estimates descending, unknown sizes last (S05-A02). See `LibraryArrangement`.
    case largestFirst = "largest"
    /// Known byte estimates ascending, unknown sizes last (S07-A40). See `LibraryArrangement`.
    case smallestFirst = "smallest"

    /// The size orders need byte estimates: the scan, the captions and the size status (S05-A02, S07-A40).
    var usesSizes: Bool { self == .largestFirst || self == .smallestFirst }

    /// Fresh and migrated stores, and any value this version does not recognize, are newest first.
    static let fallback = DisplayOrder.newestFirst

    init(stored: String?) {
        self = stored.flatMap(DisplayOrder.init(rawValue:)) ?? .fallback
    }
}

/// The metadata an ordering needs: identity and creation date. Never image data.
struct AssetEntry: Equatable, Sendable {
    let id: AssetID
    let date: Date?
    /// The Photos Favorite flag when the list was read (S07-A11). Kept in memory only.
    var isFavorite = false
    /// Photos' screenshot subtype when the list was read (S07-A33). Kept in memory only.
    var isScreenshot = false
}

enum AssetOrdering {
    /// Known dates in the chosen direction, unknown dates last, identifier ascending for ties.
    /// Largest first needs byte estimates: without any it falls back to newest first
    /// (see `LibraryArrangement.arrange`).
    static func sorted(_ entries: [AssetEntry], by order: DisplayOrder) -> [AssetEntry] {
        entries.sorted { lhs, rhs in precedes(lhs, rhs, order: order) }
    }

    static func precedes(_ lhs: AssetEntry, _ rhs: AssetEntry, order: DisplayOrder) -> Bool {
        switch (lhs.date, rhs.date) {
        case let (left?, right?) where left != right:
            return order == .oldestFirst ? left < right : left > right
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            return lhs.id.rawValue < rhs.id.rawValue
        }
    }
}

/// An immutable ordered list with an identity index, built off the main actor by the adapter.
struct OrderedAssetList: AssetList {
    let entries: [AssetEntry]
    private let positions: [AssetID: Int]

    init(_ entries: [AssetEntry]) {
        self.entries = entries
        var positions: [AssetID: Int] = [:]
        positions.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() where positions[entry.id] == nil {
            positions[entry.id] = index
        }
        self.positions = positions
    }

    var count: Int { entries.count }

    func id(at index: Int) -> AssetID {
        entries.indices.contains(index) ? entries[index].id : AssetID(rawValue: "")
    }

    func date(at index: Int) -> Date? {
        entries.indices.contains(index) ? entries[index].date : nil
    }

    func isFavorite(at index: Int) -> Bool {
        entries.indices.contains(index) ? entries[index].isFavorite : false
    }

    func index(of id: AssetID) -> Int? { positions[id] }
}

/// Zoom rules of the viewer (S02-A01). The image starts aspect-fit at 1x.
enum ZoomPolicy {
    static let minimum: CGFloat = 1
    static let maximum: CGFloat = 4
    static let doubleTap: CGFloat = 2
    private static let tolerance: CGFloat = 0.01

    static func clamp(_ scale: CGFloat) -> CGFloat {
        guard scale.isFinite else { return minimum }
        return min(max(scale, minimum), maximum)
    }

    /// Double tap toggles between fit and 2x; from any zoomed scale it returns to fit.
    static func doubleTapTarget(from scale: CGFloat) -> CGFloat {
        isZoomed(scale) ? minimum : doubleTap
    }

    /// Double-tap zoom animates unless Reduce Motion is on; then it jumps (S06-A02).
    static func animatesZoom(reduceMotion: Bool) -> Bool { !reduceMotion }

    /// Panning is possible only while zoomed in.
    static func isZoomed(_ scale: CGFloat) -> Bool { scale > minimum + tolerance }

    /// The aspect-fit size of `image` inside `bounds`.
    static func fittedSize(image: CGSize, in bounds: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let factor = min(bounds.width / image.width, bounds.height / image.height)
        return CGSize(width: image.width * factor, height: image.height * factor)
    }
}

/// The only metadata the viewer shows (P14): a locale-formatted date, or nothing when unknown.
enum ViewerDate {
    static func text(for date: Date?, locale: Locale = AppLanguage.currentLocale, timeZone: TimeZone = .current) -> String? {
        guard let date else { return nil }
        return FormatterCache.shared.dateText(date, locale: locale, timeZone: timeZone)
    }
}

/// Formatters are costly to create and every grid cell labels its date (S06-A02, S06-A03). One
/// formatter per locale and time zone, guarded by a lock; formatting itself is thread-safe.
final class FormatterCache: @unchecked Sendable {
    static let shared = FormatterCache()
    private let lock = NSLock()
    private var dates: [String: DateFormatter] = [:]
    private var numbers: [String: NumberFormatter] = [:]

    /// Bounded: the user changes locale or time zone rarely; past the bound the cache starts over.
    static let limit = 8

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return dates.count + numbers.count
    }

    func dateText(_ date: Date, locale: Locale, timeZone: TimeZone) -> String {
        let key = locale.identifier + "|" + timeZone.identifier
        lock.lock()
        let formatter: DateFormatter
        if let cached = dates[key] {
            formatter = cached
        } else {
            formatter = DateFormatter()
            formatter.locale = locale
            formatter.timeZone = timeZone
            formatter.dateStyle = .long
            formatter.timeStyle = .none
            if dates.count >= Self.limit { dates.removeAll() }
            dates[key] = formatter
        }
        lock.unlock()
        return formatter.string(from: date)
    }

    func numberText(_ value: Int, locale: Locale) -> String {
        lock.lock()
        let formatter: NumberFormatter
        if let cached = numbers[locale.identifier] {
            formatter = cached
        } else {
            formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            if numbers.count >= Self.limit { numbers.removeAll() }
            numbers[locale.identifier] = formatter
        }
        lock.unlock()
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

/// Filmstrip scrubbing in item units (S02-A02). The content follows the finger, so dragging
/// right brings earlier items under the centered highlight.
enum FilmstripMath {
    /// Width of one filmstrip cell including its gap, in points.
    static let pitch: CGFloat = 46

    /// Item offset for a horizontal finger translation.
    static func itemOffset(translation: CGFloat) -> Double {
        Double(-translation / pitch)
    }

    /// The item under a touch at `x`, for a strip centered on `position` with width `width`.
    static func index(atX x: CGFloat, width: CGFloat, position: Double, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let raw = position + Double((x - width / 2) / pitch)
        let index = Int(raw.rounded())
        return (0..<count).contains(index) ? index : nil
    }

    static func clampedIndex(_ position: Double, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(Int(position.rounded()), 0), count - 1)
    }
}

/// Chooses what to show when the selected asset disappears (docs/ARCHITECTURE.md): the adjacent
/// surviving item from the previous order, previous first, then the opposite direction, else nothing.
enum AdjacentSelection {
    static let searchLimit = 256

    static func survivor(
        of index: Int, previous: any AssetList, current: any AssetList
    ) -> AssetID? {
        guard current.count > 0 else { return nil }
        let lowerBound = max(0, index - searchLimit)
        let upperBound = min(previous.count - 1, index + searchLimit)
        if index - 1 >= lowerBound {
            for candidate in stride(from: index - 1, through: lowerBound, by: -1) {
                let id = previous.id(at: candidate)
                if current.index(of: id) != nil { return id }
            }
        }
        if index + 1 <= upperBound {
            for candidate in (index + 1)...upperBound {
                let id = previous.id(at: candidate)
                if current.index(of: id) != nil { return id }
            }
        }
        return nil
    }
}
