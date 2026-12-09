import Photos

/// Inspects and deletes Photos assets (S04-A03 to S04-A05). Every deletion is one
/// `PHAssetChangeRequest.deleteAssets` request, so Photos always shows its own confirmation: the app
/// cannot bypass it. No image data and no network access. Photos objects stay inside the nonisolated
/// helpers; only identifiers and values cross the boundary.
@MainActor
final class PhotoKitDeletion: DeletionPerformer {
    func inspect(_ ids: [AssetID]) async -> [AssetID: DeletionCheck] {
        await Self.inspect(ids.map(\.rawValue))
    }

    func delete(_ ids: [AssetID]) async -> DeletionResult {
        await Self.delete(ids.map(\.rawValue))
    }

    /// Known primary still estimates only; unknown ones are left out (S05-A06).
    func byteEstimates(_ ids: [AssetID]) async -> [AssetID: Int64] {
        await Self.byteEstimates(ids.map(\.rawValue))
    }

    func creationDates(_ ids: [AssetID]) async -> [AssetID: Date] {
        await Self.creationDates(ids.map(\.rawValue))
    }

    /// Metadata only: a fetch of the assets' records, no image or network request.
    nonisolated static func creationDates(_ identifiers: [String]) async -> [AssetID: Date] {
        var dates: [AssetID: Date] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil).enumerateObjects { asset, _, _ in
            if let date = asset.creationDate { dates[AssetID(rawValue: asset.localIdentifier)] = date }
        }
        return dates
    }

    nonisolated static func byteEstimates(_ identifiers: [String]) async -> [AssetID: Int64] {
        PhotoKitSizes.estimates(for: identifiers).compactMapValues(\.bytes)
    }

    /// A fresh fetch, so capability and existence reflect changes made outside the app.
    nonisolated static func inspect(_ identifiers: [String]) async -> [AssetID: DeletionCheck] {
        var found: [String: DeletionCheck] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil).enumerateObjects { asset, _, _ in
            found[asset.localIdentifier] =
                asset.canPerform(.delete) ? .deletable(isLive: asset.mediaSubtypes.contains(.photoLive)) : .readOnly
        }
        var checks: [AssetID: DeletionCheck] = [:]
        for identifier in identifiers {
            checks[AssetID(rawValue: identifier)] = found[identifier] ?? .missing
        }
        return checks
    }

    /// Deletes the assets that still exist. Only those are reported as deleted: an identifier Photos
    /// no longer knows never counts as a success.
    nonisolated static func delete(_ identifiers: [String]) async -> DeletionResult {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        guard assets.count > 0 else { return .failed }
        var included: Set<AssetID> = []
        assets.enumerateObjects { asset, _, _ in included.insert(AssetID(rawValue: asset.localIdentifier)) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
            return .deleted(included)
        } catch {
            return isCancellation(error) ? .cancelled : .failed
        }
    }

    /// The user tapped Don't Allow in the system confirmation.
    nonisolated static func isCancellation(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == PHPhotosErrorDomain, error.code == PHPhotosError.Code.userCancelled.rawValue { return true }
        return error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
    }
}
