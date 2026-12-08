import Foundation

/// Photos read/write authorization as the app understands it (S01-A01, S01-A02).
/// `unknown` keeps a future system value distinct instead of guessing what it allows.
enum PhotoAuthorization: Equatable, Sendable {
    case notDetermined
    case restricted
    case denied
    case authorized
    case limited
    case unknown(rawValue: Int)

    var allowsBrowsing: Bool { self == .authorized || self == .limited }
}

/// The top-level surface the app shows for an authorization state.
enum AccessScreen: Equatable {
    /// Explain access once; the system prompt appears only after Continue.
    case explain
    /// The system prompt is up; never offer a second request meanwhile.
    case requesting
    case gallery(limited: Bool)
    /// Offer system Settings.
    case denied
    /// Explain that a device policy prevents access; Settings cannot change it.
    case restricted
    /// An authorization value this build does not recognize.
    case unsupported

    init(_ authorization: PhotoAuthorization) {
        switch authorization {
        case .notDetermined: self = .explain
        case .authorized: self = .gallery(limited: false)
        case .limited: self = .gallery(limited: true)
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .unknown: self = .unsupported
        }
    }
}
