import Photos

/// Byte estimates from Photos resource metadata (S05-A02, S05-A06). Reads no image data, makes no
/// request and never allows network access. The estimate is the primary still resource only (the
/// original photo; not a Live Photo's motion, not an edit's rendered copy).
///
/// Photos has no public size property: `PHAssetResource` answers the `fileSize` key through key-value
/// coding. It is read only when the resource responds to it, so a future SDK without it gives
/// `.unknown` instead of an exception. Recorded as a platform risk in docs/status/CHECKPOINT.md.
enum PhotoKitSizes {
    private static let sizeKey = "fileSize"

    static func estimate(of asset: PHAsset) -> ByteEstimate {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let primary = resources.first(where: { $0.type == .photo }) ?? resources.first(where: { $0.type == .fullSizePhoto })
        else { return .unknown }
        guard primary.responds(to: NSSelectorFromString(sizeKey)),
            let number = primary.value(forKey: sizeKey) as? NSNumber, number.int64Value > 0
        else { return .unknown }
        return .known(number.int64Value)
    }

    /// One fetch for the batch; identifiers Photos no longer knows are left out (unknown).
    static func estimates(for identifiers: [String]) -> [AssetID: ByteEstimate] {
        guard !identifiers.isEmpty else { return [:] }
        var found: [AssetID: ByteEstimate] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil).enumerateObjects { asset, _, _ in
            found[AssetID(rawValue: asset.localIdentifier)] = estimate(of: asset)
        }
        return found
    }
}
