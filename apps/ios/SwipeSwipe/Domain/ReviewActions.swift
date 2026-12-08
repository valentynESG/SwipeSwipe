import CoreGraphics
import Foundation

/// The review actions (P04, S07-A04): left queues for deletion, right is Skip, up is Favorite.
enum ReviewAction: Equatable, Sendable {
    case skip
    case favorite
    case queue
}

/// What a finished swipe asks for (S07-A04 r3). Down leaves the viewer without changing the photo.
enum SwipeIntent: Equatable, Sendable {
    case action(ReviewAction)
    case returnToGrid
}

/// Turns a finished one-finger swipe on the fit-scale viewer into an intent (S03-A04, S07-A04).
enum SwipeClassifier {
    /// The distance along the dominant axis that a swipe must cross, in points.
    static let threshold: CGFloat = 60
    /// Axes closer than this, in points, count as a diagonal tie.
    static let tieTolerance: CGFloat = 1

    /// The dominant axis decides; ties and short swipes are ignored. Left queues, right skips,
    /// up favorites and down returns to the grid. UIKit's y axis points down.
    static func intent(for translation: CGSize) -> SwipeIntent? {
        let horizontal = translation.width
        let vertical = translation.height
        guard horizontal.isFinite, vertical.isFinite else { return nil }
        let across = abs(horizontal)
        let along = abs(vertical)
        guard abs(across - along) >= tieTolerance else { return nil }
        if across > along {
            if horizontal >= threshold { return .action(.skip) }
            return -horizontal >= threshold ? .action(.queue) : nil
        }
        if vertical >= threshold { return .returnToGrid }
        return -vertical >= threshold ? .action(.favorite) : nil
    }
}

/// A single tap on the photo (S07-A04 r3): the left half goes back, the right half goes forward, in the
/// displayed order. The halves follow the screen, not the reading direction.
enum NavigationTap: Equatable, Sendable {
    case previous
    case next

    /// The zone of a tap at `x` in a photo `width` points wide; `nil` for an unusable geometry.
    static func zone(x: CGFloat, width: CGFloat) -> NavigationTap? {
        guard x.isFinite, width.isFinite, width > 0 else { return nil }
        return x < width / 2 ? .previous : .next
    }

    /// The neighbor in the displayed order, or `nil` at the first or last photo.
    func target(from id: AssetID, in assets: any AssetList) -> AssetID? {
        guard let index = assets.index(of: id) else { return nil }
        let candidate = self == .previous ? index - 1 : index + 1
        guard candidate >= 0, candidate < assets.count else { return nil }
        return assets.id(at: candidate)
    }
}

/// The viewer card during gestures and their animations (S07-A05 r3).
enum CardMotion: Equatable, Sendable {
    enum Exit: Equatable, Sendable {
        /// Queued: the card leaves to the left.
        case left
        /// Skipped: the card leaves to the right.
        case right
        /// Back to the grid: the viewer follows the finger down and shrinks away.
        case down
    }

    /// Centered. `animated` settles back from a drag; a photo reached by an action appears in place.
    case rest(animated: Bool)
    /// Following the finger, in points: horizontally, down, or slightly up (resisted).
    case dragging(CGSize)
    /// An accepted swipe or button leaves in its direction while its work runs.
    case leaving(Exit)
    /// A photo reached by a navigation tap starts here, one width beyond the edge it comes from, and
    /// then settles: `.next` comes in from the right, `.previous` from the left.
    case arriving(NavigationTap)

    /// The largest tilt, in degrees, reached at one card width of travel.
    static let maximumTilt: Double = 8
    /// How long the card takes to leave, in seconds, when motion is allowed.
    static let exitDuration: TimeInterval = 0.24
    /// An upward drag moves this fraction of the finger's travel: Favorite does not leave the screen.
    static let upwardResistance: CGFloat = 0.25
    /// The smallest scale of a viewer being dragged down.
    static let minimumDismissScale: CGFloat = 0.7

    /// The offset to follow for a drag along its dominant axis, or `nil` for a tie.
    static func follow(_ translation: CGSize) -> CGSize? {
        guard translation.width.isFinite, translation.height.isFinite,
            abs(translation.width) != abs(translation.height)
        else { return nil }
        if abs(translation.width) > abs(translation.height) {
            return CGSize(width: translation.width, height: 0)
        }
        let vertical = translation.height > 0 ? translation.height : translation.height * upwardResistance
        return CGSize(width: 0, height: vertical)
    }

    /// The card's offset in a container of `size`.
    func offset(in size: CGSize) -> CGSize {
        switch self {
        case .rest: return .zero
        case let .dragging(value): return value
        case .leaving(.left): return CGSize(width: -(size.width * 1.4), height: 0)
        case .leaving(.right): return CGSize(width: size.width * 1.4, height: 0)
        case .leaving(.down): return CGSize(width: 0, height: size.height)
        case .arriving(.next): return CGSize(width: size.width, height: 0)
        case .arriving(.previous): return CGSize(width: -size.width, height: 0)
        }
    }

    /// Degrees of tilt for horizontal travel, proportional and capped, leaning the way the card moves.
    func tilt(width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        switch self {
        case .dragging, .leaving(.left), .leaving(.right):
            let dx = offset(in: CGSize(width: width, height: 0)).width
            let progress = Double(min(1, abs(dx) / width))
            return (dx < 0 ? -1 : 1) * Self.maximumTilt * progress
        case .rest, .leaving(.down), .arriving:
            return 0
        }
    }

    /// The card's scale: it shrinks as it is dragged down to dismiss.
    func scale(height: CGFloat) -> CGFloat {
        guard height > 0 else { return 1 }
        switch self {
        case let .dragging(value) where value.height > 0:
            return max(Self.minimumDismissScale, 1 - (value.height / height) * 0.5)
        case .leaving(.down):
            return Self.minimumDismissScale
        default:
            return 1
        }
    }

    /// Which action's next photo shows underneath, if any: horizontal travel only.
    var revealedAction: ReviewAction? {
        switch self {
        case let .dragging(value) where value.width < 0: return .queue
        case let .dragging(value) where value.width > 0: return .skip
        case .leaving(.left): return .queue
        case .leaving(.right): return .skip
        default: return nil
        }
    }

    var isLeaving: Bool {
        if case .leaving = self { return true }
        return false
    }
}

/// Where a review action goes next (S03-A01, S03-A05). There is no wraparound and no session:
/// the next unreviewed photo after the current one in the displayed order, or nothing.
enum ReviewTraversal {
    static func next(after id: AssetID, in assets: any AssetList, reviewed: Set<AssetID>) -> AssetID? {
        guard let index = assets.index(of: id) else { return nil }
        var candidate = index + 1
        while candidate < assets.count {
            let next = assets.id(at: candidate)
            if !reviewed.contains(next) { return next }
            candidate += 1
        }
        return nil
    }

    /// The nearest unreviewed photo before the current one in the displayed order (S04-A01, D04).
    static func previous(before id: AssetID, in assets: any AssetList, reviewed: Set<AssetID>) -> AssetID? {
        guard let index = assets.index(of: id) else { return nil }
        var candidate = index - 1
        while candidate >= 0 {
            let previous = assets.id(at: candidate)
            if !reviewed.contains(previous) { return previous }
            candidate -= 1
        }
        return nil
    }

    static func hasUnreviewed(in assets: any AssetList, reviewed: Set<AssetID>) -> Bool {
        guard reviewed.count < assets.count else {
            return (0..<assets.count).contains { !reviewed.contains(assets.id(at: $0)) }
        }
        return true
    }
}

// MARK: Ports

/// The favorite flag as Photos reports it now.
enum FavoriteReading: Equatable, Sendable {
    case value(Bool)
    /// The asset is gone or outside the authorized scope.
    case missing
    case failed
}

/// The result of one favorite change in Photos.
enum FavoriteWriting: Equatable, Sendable {
    case changed
    case missing
    /// Photos refused the change. Trying again may succeed.
    case rejected
    /// Photos does not allow changing this asset's properties, so trying again cannot succeed.
    case notEditable
}

/// Reads and changes the system Photos favorite flag (P13). It never deletes and never downloads.
@MainActor
protocol FavoriteMutator: AnyObject {
    func readFavorite(_ id: AssetID) async -> FavoriteReading
    func setFavorite(_ id: AssetID, to value: Bool) async -> FavoriteWriting
}

/// One journaled favorite change, saved before Photos is asked (docs/ARCHITECTURE.md Operation + Item).
struct FavoriteIntent: Equatable, Sendable {
    enum Kind: String, Sendable {
        case favorite
        case undoFavorite
    }

    let operationID: UUID
    let kind: Kind
    let assetID: AssetID
    let priorFavorite: Bool
    let intendedFavorite: Bool
}

enum IntentOutcome: String, Sendable {
    case succeeded
    case failed
}

/// A review change saved together with a journal outcome.
enum ReviewChange: Equatable, Sendable {
    case mark(AssetID)
    case clear(AssetID)
}

struct LocalStoreUnavailable: Error, Equatable {}

/// Review progress and the favorite intent journal. Every call returns only after the change is
/// saved, or throws: the app never advances on an unsaved review (S03 storage).
@MainActor
protocol ReviewStore: AnyObject {
    func reviewedIDs() -> Set<AssetID>
    func setReviewed(_ id: AssetID, at date: Date) throws
    func recordIntent(_ intent: FavoriteIntent, at date: Date) throws
    /// Saves the outcome and the review change atomically.
    func finishIntent(_ operationID: UUID, outcome: IntentOutcome, review: ReviewChange?, at date: Date) throws
}

/// Success feedback for an accepted action. The system haptics setting decides whether it is felt.
@MainActor
protocol ActionFeedback: AnyObject {
    func actionSucceeded()
}
