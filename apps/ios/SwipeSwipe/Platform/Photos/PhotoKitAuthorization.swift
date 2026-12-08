import Photos
import PhotosUI
import UIKit

/// Read/write Photos authorization (docs/OFFLINE-PRIVACY.md: `.readWrite` with a usage description).
@MainActor
final class PhotoKitAuthorization: PhotoAuthorizing {
    func currentStatus() -> PhotoAuthorization {
        Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func requestReadWrite() async -> PhotoAuthorization {
        Self.map(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    nonisolated static func map(_ status: PHAuthorizationStatus) -> PhotoAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorized: return .authorized
        case .limited: return .limited
        @unknown default: return .unknown(rawValue: status.rawValue)
        }
    }
}

/// Opens system Settings and the limited-library picker, only on the user's request.
@MainActor
final class UIKitSystemAccess: SystemAccessActions {
    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func presentLimitedLibraryPicker() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
            var top = scene.windows.first(where: \.isKeyWindow)?.rootViewController
        else { return }
        while let presented = top.presentedViewController {
            top = presented
        }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
    }
}
