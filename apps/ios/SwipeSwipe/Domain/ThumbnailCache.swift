import UIKit

/// A deterministic, cost-limited LRU cache of decoded thumbnails. Memory only; never persisted.
struct ThumbnailCache {
    private struct Entry {
        let image: DecodedImage
        let cost: Int
        var stamp: UInt64
    }

    let costLimit: Int
    private var entries: [AssetID: Entry] = [:]
    private var clock: UInt64 = 0
    private(set) var totalCost = 0

    init(costLimit: Int) {
        self.costLimit = costLimit
    }

    var count: Int { entries.count }
    var ids: Set<AssetID> { Set(entries.keys) }

    func contains(_ id: AssetID) -> Bool { entries[id] != nil }

    /// Returns the image and marks it recently used.
    mutating func image(for id: AssetID) -> UIImage? {
        guard var entry = entries[id] else { return nil }
        clock += 1
        entry.stamp = clock
        entries[id] = entry
        return entry.image.image
    }

    /// Reads without changing recency, for rendering.
    func peek(_ id: AssetID) -> UIImage? { entries[id]?.image.image }

    /// Inserts and returns the identifiers evicted to stay within the limit, least recently used first.
    /// `protecting` (for example visible thumbnails) is evicted only when nothing else is left.
    /// An image larger than the whole limit is not kept.
    @discardableResult
    mutating func insert(_ image: DecodedImage, for id: AssetID, protecting: Set<AssetID> = []) -> [AssetID] {
        remove(id)
        let cost = image.byteCost
        guard cost <= costLimit else { return [id] }
        clock += 1
        entries[id] = Entry(image: image, cost: cost, stamp: clock)
        totalCost += cost
        var evicted: [AssetID] = []
        while totalCost > costLimit {
            let candidates = entries.filter { $0.key != id && !protecting.contains($0.key) }
            let pool = candidates.isEmpty ? entries.filter { $0.key != id } : candidates
            guard let oldest = pool.min(by: { $0.value.stamp < $1.value.stamp })?.key else { break }
            remove(oldest)
            evicted.append(oldest)
        }
        return evicted
    }

    mutating func remove(_ id: AssetID) {
        if let old = entries.removeValue(forKey: id) {
            totalCost -= old.cost
        }
    }

    /// Removes everything except `keep`; returns the removed identifiers.
    @discardableResult
    mutating func removeAll(keeping keep: Set<AssetID> = []) -> [AssetID] {
        let removed = entries.keys.filter { !keep.contains($0) }
        for id in removed {
            remove(id)
        }
        return removed
    }
}

/// Bounds Photos preheating to one viewport before and after the visible items (max 120 extra).
enum PreheatWindow {
    static func range(visible: ClosedRange<Int>, count: Int, maxExtra: Int) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let lower = min(max(0, visible.lowerBound), count - 1)
        let upper = min(max(lower, visible.upperBound), count - 1)
        let side = min(upper - lower + 1, max(0, maxExtra) / 2)
        return max(0, lower - side)..<min(count, upper + 1 + side)
    }
}
