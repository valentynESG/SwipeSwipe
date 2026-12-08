import Foundation

// S07 r11 domain: the media filter, screenshot grouping and group sorting (S07-A32 to S07-A35). Values only:
// identifiers, dates, the screenshot flag and normalized similarity vectors; no Photos objects, no images.

/// Which photos the gallery shows after Latest N (S07-A32, S07-A33).
enum MediaFilter: String, CaseIterable, Sendable {
    case all
    /// Photos' screenshot subtype.
    case screenshots

    static let fallback = MediaFilter.all

    init(stored: String?) { self = stored.flatMap(MediaFilter.init(rawValue:)) ?? .fallback }
}

/// How screenshots are grouped (S07-A32). Applies only while the media filter is Screenshots.
enum Grouping: String, CaseIterable, Sendable {
    case off
    /// A new session after a gap of more than `ScreenshotGrouping.sessionGap`.
    case session
    /// On-device visual similarity (S07-A35).
    case similarity

    static let fallback = Grouping.off

    init(stored: String?) { self = stored.flatMap(Grouping.init(rawValue:)) ?? .fallback }
}

/// The order of groups (S07-A33).
enum GroupOrder: String, CaseIterable, Sendable {
    /// Count descending, then the newest screenshot descending, then the first identifier ascending.
    case largestFirst = "largest"
    /// The newest screenshot descending, then count descending, then the first identifier ascending.
    case newestFirst = "newest"

    static let fallback = GroupOrder.largestFirst

    init(stored: String?) { self = stored.flatMap(GroupOrder.init(rawValue:)) ?? .fallback }
}

/// The filter, grouping and group sort the gallery shows. Independent values (S07-A34): the photo sort is
/// `DisplayOrder`, kept beside this.
struct GalleryPresentation: Equatable, Sendable {
    var media: MediaFilter = .fallback
    /// Kept while All Photos is shown; applies again with Screenshots.
    var grouping: Grouping = .fallback
    var groupOrder: GroupOrder = .fallback

    /// The effective grouping: none unless Screenshots is chosen.
    var activeGrouping: Grouping { media == .screenshots ? grouping : .off }
    var isGrouped: Bool { activeGrouping != .off }
}

/// One section of the grouped grid: a contiguous range of the displayed list (S07-A33).
struct AssetGroup: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case session
        case similar
        /// No local thumbnail, or the analysis failed: a one-photo group (S07-A35).
        case notCompared
    }

    let kind: Kind
    /// Positions in the displayed list.
    let range: Range<Int>
    /// The newest and oldest known creation dates in the group.
    let newest: Date?
    let oldest: Date?

    var count: Int { range.count }
}

/// A screenshot's Vision feature print as a unit-length vector, memory only (S07-A35).
struct SimilarityPrint: Equatable, Sendable {
    let vector: [Float]

    /// Normalizes `values` to unit length; `nil` for an empty or zero vector.
    init?(_ values: [Float]) {
        let length = values.reduce(Float(0)) { $0 + $1 * $1 }.squareRoot()
        guard !values.isEmpty, length > 0, length.isFinite else { return nil }
        vector = values.map { $0 / length }
    }

    /// Euclidean distance between unit vectors: 0 (same) to 2 (opposite). Different lengths never match.
    func distance(to other: SimilarityPrint) -> Float {
        guard vector.count == other.vector.count else { return .infinity }
        var sum: Float = 0
        for index in vector.indices {
            let delta = vector[index] - other.vector[index]
            sum += delta * delta
        }
        return sum.squareRoot()
    }
}

/// Analysis state of By Similarity (S07-A35): `nil` in a snapshot means not running.
struct SimilarityProgress: Equatable, Sendable {
    let done: Int
    let total: Int
}

/// Media filter, grouping and group sorting (S07-A33, S07-A35). Pure: the adapter runs it off the main actor.
enum ScreenshotGrouping {
    /// A new session starts when the gap to the previous screenshot exceeds this.
    static let sessionGap: TimeInterval = 10 * 60
    /// Unit-vector distance under which a screenshot joins a group's first member. A single constant.
    static let similarityThreshold: Float = 0.6

    static func filtered(_ entries: [AssetEntry], media: MediaFilter) -> [AssetEntry] {
        switch media {
        case .all: return entries
        case .screenshots: return entries.filter(\.isScreenshot)
        }
    }

    /// Sessions in creation order: consecutive dated screenshots at most `sessionGap` apart; each undated
    /// screenshot is its own group. Members newest first.
    static func sessions(_ entries: [AssetEntry], gap: TimeInterval = sessionGap) -> [[AssetEntry]] {
        let ordered = AssetOrdering.sorted(entries, by: .oldestFirst)
        var groups: [[AssetEntry]] = []
        var current: [AssetEntry] = []
        var last: Date?
        for entry in ordered {
            guard let date = entry.date else {
                groups.append([entry])
                continue
            }
            if let last, date.timeIntervalSince(last) > gap, !current.isEmpty {
                groups.append(current)
                current = []
            }
            current.append(entry)
            last = date
        }
        if !current.isEmpty { groups.append(current) }
        return groups.map { AssetOrdering.sorted($0, by: .newestFirst) }
    }

    /// Similar groups (S07-A35): newest first, each screenshot joins the first group whose first member is
    /// within `threshold`, else starts one. A screenshot without a print is its own `.notCompared` group.
    static func similar(
        _ entries: [AssetEntry], prints: [AssetID: SimilarityPrint?], threshold: Float = similarityThreshold
    ) -> [(kind: AssetGroup.Kind, members: [AssetEntry])] {
        var groups: [(seed: SimilarityPrint?, members: [AssetEntry])] = []
        for entry in AssetOrdering.sorted(entries, by: .newestFirst) {
            guard let print = prints[entry.id] ?? nil else {
                groups.append((nil, [entry]))
                continue
            }
            if let index = groups.firstIndex(where: { group in
                guard let seed = group.seed else { return false }
                return seed.distance(to: print) <= threshold
            }) {
                groups[index].members.append(entry)
            } else {
                groups.append((print, [entry]))
            }
        }
        return groups.map { ($0.seed == nil ? .notCompared : .similar, $0.members) }
    }

    /// Orders groups whose members are already newest first.
    static func sorted(
        _ groups: [(kind: AssetGroup.Kind, members: [AssetEntry])], by order: GroupOrder
    ) -> [(kind: AssetGroup.Kind, members: [AssetEntry])] {
        func newest(_ members: [AssetEntry]) -> Date? { members.compactMap(\.date).max() }
        func firstID(_ members: [AssetEntry]) -> String { members.first?.id.rawValue ?? "" }
        let keyed = groups.map { ($0, newest($0.members)) }
        return keyed.sorted { lhs, rhs in
            let (left, leftNewest) = lhs
            let (right, rightNewest) = rhs
            let byCount = left.members.count != right.members.count
            let byDate = leftNewest != rightNewest
            func dateFirst() -> Bool {
                // Known dates before unknown ones.
                switch (leftNewest, rightNewest) {
                case let (l?, r?): return l > r
                case (.some, nil): return true
                default: return false
                }
            }
            switch order {
            case .largestFirst:
                if byCount { return left.members.count > right.members.count }
                if byDate { return dateFirst() }
            case .newestFirst:
                if byDate { return dateFirst() }
                if byCount { return left.members.count > right.members.count }
            }
            return firstID(left.members) < firstID(right.members)
        }.map(\.0)
    }

    /// Flattens sorted groups into the displayed list and its sections.
    static func flatten(
        _ groups: [(kind: AssetGroup.Kind, members: [AssetEntry])]
    ) -> (entries: [AssetEntry], groups: [AssetGroup]) {
        var entries: [AssetEntry] = []
        var sections: [AssetGroup] = []
        for group in groups {
            let start = entries.count
            entries.append(contentsOf: group.members)
            let dates = group.members.compactMap(\.date)
            sections.append(
                AssetGroup(kind: group.kind, range: start..<entries.count, newest: dates.max(), oldest: dates.min()))
        }
        return (entries, sections)
    }
}

/// The displayed list for a presentation (S07-A33): Latest N, then the media filter, then grouping, then the
/// photo or group sort. `groups` is `nil` for a flat list. `similarityPending` means By Similarity is chosen
/// but prints are still missing: the list is the flat screenshots, newest first.
struct PresentedLibrary: Sendable {
    let entries: [AssetEntry]
    let groups: [AssetGroup]?
    let similarityPending: Bool

    static func arrange(
        _ all: [AssetEntry], order: DisplayOrder, scope: LibraryScope, sizes: [AssetID: ByteEstimate],
        presentation: GalleryPresentation, prints: [AssetID: SimilarityPrint?]
    ) -> PresentedLibrary {
        let scoped = LibraryArrangement.scoped(all, scope: scope)
        let shown = ScreenshotGrouping.filtered(scoped, media: presentation.media)
        switch presentation.activeGrouping {
        case .off:
            let arranged = LibraryArrangement.arrange(shown, order: order, scope: .all, sizes: sizes)
            return PresentedLibrary(entries: arranged, groups: nil, similarityPending: false)
        case .session:
            let groups = ScreenshotGrouping.sessions(shown).map { (kind: AssetGroup.Kind.session, members: $0) }
            let flat = ScreenshotGrouping.flatten(ScreenshotGrouping.sorted(groups, by: presentation.groupOrder))
            return PresentedLibrary(entries: flat.entries, groups: flat.groups, similarityPending: false)
        case .similarity:
            guard shown.allSatisfy({ prints.keys.contains($0.id) }) else {
                return PresentedLibrary(
                    entries: AssetOrdering.sorted(shown, by: .newestFirst), groups: nil, similarityPending: true)
            }
            let groups = ScreenshotGrouping.similar(shown, prints: prints)
            let flat = ScreenshotGrouping.flatten(ScreenshotGrouping.sorted(groups, by: presentation.groupOrder))
            return PresentedLibrary(entries: flat.entries, groups: flat.groups, similarityPending: false)
        }
    }

    /// Screenshots that By Similarity still has to analyze, newest first.
    static func missingPrints(
        _ all: [AssetEntry], scope: LibraryScope, presentation: GalleryPresentation,
        prints: [AssetID: SimilarityPrint?]
    ) -> [AssetID] {
        guard presentation.activeGrouping == .similarity else { return [] }
        let shown = ScreenshotGrouping.filtered(LibraryArrangement.scoped(all, scope: scope), media: .screenshots)
        return AssetOrdering.sorted(shown, by: .newestFirst).compactMap { prints.keys.contains($0.id) ? nil : $0.id }
    }
}
