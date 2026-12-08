import Photos
import UIKit
import Vision

/// By Similarity (S07-A35): one Vision image feature print per screenshot, from its local thumbnail only.
/// The image request is synchronous on the caller's queue, never allows network access and never asks for
/// the original; the print is reduced to a unit vector and kept in memory by the caller. Nothing is
/// classified, labelled, stored or logged. `nil` means not comparable (no local thumbnail, or Vision failed).
enum VisionScreenshotPrints {
    /// Long side of the analyzed thumbnail, in pixels.
    static let side = 300

    /// Offline, synchronous, fast: a local thumbnail or nothing.
    static func imageOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.isSynchronous = true
        options.deliveryMode = .fastFormat
        options.resizeMode = .fast
        options.version = .current
        return options
    }

    static func print(for asset: PHAsset, manager: PHImageManager) -> SimilarityPrint? {
        var cgImage: CGImage?
        manager.requestImage(
            for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit,
            options: imageOptions()
        ) { image, info in
            if (info?[PHImageResultIsInCloudKey] as? Bool) == true, image == nil { return }
            cgImage = image?.cgImage
        }
        guard let cgImage else { return nil }
        let request = VNGenerateImageFeaturePrintRequest()
        // One fixed revision, so distances are comparable on every supported iOS version.
        request.revision = VNGenerateImageFeaturePrintRequestRevision1
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([request])) != nil,
            let observation = request.results?.first as? VNFeaturePrintObservation
        else { return nil }
        return SimilarityPrint(floats(of: observation))
    }

    private static func floats(of observation: VNFeaturePrintObservation) -> [Float] {
        let data = observation.data
        switch observation.elementType {
        case .float:
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self).prefix(observation.elementCount)) }
        case .double:
            return data.withUnsafeBytes {
                $0.bindMemory(to: Double.self).prefix(observation.elementCount).map { Float($0) }
            }
        default:
            return []
        }
    }
}
