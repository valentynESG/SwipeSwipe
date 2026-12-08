import Photos

/// Reads and sets the system Photos favorite flag (S03-A02, S03-A03, P13). It changes only
/// `isFavorite`: no deletion, no image data and no network access. Photos objects stay inside the
/// nonisolated helpers; only identifiers and Booleans cross the boundary.
@MainActor
final class PhotoKitFavorites: FavoriteMutator {
    func readFavorite(_ id: AssetID) async -> FavoriteReading {
        await Self.read(id.rawValue)
    }

    func setFavorite(_ id: AssetID, to value: Bool) async -> FavoriteWriting {
        await Self.write(id.rawValue, value)
    }

    /// A fresh fetch, so the flag reflects changes made outside the app.
    nonisolated static func read(_ identifier: String) async -> FavoriteReading {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            return .missing
        }
        return .value(asset.isFavorite)
    }

    nonisolated static func write(_ identifier: String, _ value: Bool) async -> FavoriteWriting {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            return .missing
        }
        guard asset.canPerform(.properties) else { return .notEditable }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).isFavorite = value
            }
            return .changed
        } catch {
            return .rejected
        }
    }
}
