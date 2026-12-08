import SwiftUI
import UIKit

/// An aspect-fit image that pinches between 1x and 4x, pans only while zoomed, and toggles
/// fit and 2x on double tap (S02-A01, ZoomPolicy). Zoom resets when the photo changes.
/// At fit scale a one-finger swipe is reported for the review actions (S03-A04); zoomed, it pans.
/// A single tap reports its side for previous and next (S07-A04). It waits for the double tap and the
/// swipe to fail, so a zoom or a completed swipe never also counts as a tap.
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage?
    let identity: AssetID?
    let label: String
    let position: String
    var swipe = SwipeHandlers()
    /// Off in the queue preview (S07-A28): no swipe is recognized, no tap navigates, and VoiceOver
    /// offers no previous or next. Pinch and double-tap zoom stay.
    var navigates = true

    /// Swipe and zoom callbacks. Translations are in points; y grows downward.
    struct SwipeHandlers {
        var changed: (CGSize) -> Void = { _ in }
        var ended: (CGSize) -> Void = { _ in }
        var cancelled: () -> Void = {}
        var zoomChanged: (Bool) -> Void = { _ in }
        /// A single tap at fit scale on the left or right half of the photo view.
        var tapped: (NavigationTap) -> Void = { _ in }
    }

    func makeUIView(context: Context) -> ZoomingScrollView {
        ZoomingScrollView()
    }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {
        view.swipe = swipe
        view.navigates = navigates
        view.display(image, identity: identity)
        view.accessibilityLabel = label
        view.position = position
    }
}

final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var identity: AssetID?
    private var laidOutBounds: CGSize = .zero
    private let swipeRecognizer = UIPanGestureRecognizer()
    private let swipeGate = SwipeGate()
    private var reportedZoomed = false
    var swipe = ZoomableImageView.SwipeHandlers()
    private var navigationActions: [UIAccessibilityCustomAction] = []

    var navigates = true {
        didSet {
            guard navigates != oldValue else { return }
            swipeRecognizer.isEnabled = navigates
            accessibilityCustomActions = navigates ? navigationActions : []
        }
    }

    var position = "" {
        didSet { updateAccessibilityValue() }
    }

    init() {
        super.init(frame: .zero)
        delegate = self
        minimumZoomScale = ZoomPolicy.minimum
        maximumZoomScale = ZoomPolicy.maximum
        bouncesZoom = false
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        imageView.contentMode = .scaleAspectFit
        imageView.accessibilityIgnoresInvertColors = true
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)

        swipeRecognizer.addTarget(self, action: #selector(handleSwipe(_:)))
        swipeRecognizer.maximumNumberOfTouches = 1
        swipeGate.scrollView = self
        swipeRecognizer.delegate = swipeGate
        addGestureRecognizer(swipeRecognizer)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        singleTap.require(toFail: doubleTap)
        singleTap.require(toFail: swipeRecognizer)
        addGestureRecognizer(singleTap)

        isAccessibilityElement = true
        accessibilityIdentifier = "viewer.image"
        accessibilityTraits = .image
        // VoiceOver cannot aim at a half of the photo: previous and next are custom actions instead.
        navigationActions = [
            UIAccessibilityCustomAction(name: NSLocalizedString("viewer.previous", comment: "Previous photo")) {
                [weak self] _ in
                self?.swipe.tapped(.previous)
                return true
            },
            UIAccessibilityCustomAction(name: NSLocalizedString("viewer.next", comment: "Next photo")) {
                [weak self] _ in
                self?.swipe.tapped(.next)
                return true
            },
        ]
        accessibilityCustomActions = navigationActions
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var currentZoom: CGFloat { zoomScale }

    func display(_ image: UIImage?, identity: AssetID?) {
        if identity != self.identity {
            self.identity = identity
            setZoomScale(ZoomPolicy.minimum, animated: false)
        }
        guard imageView.image !== image else { return }
        let previousSize = imageView.image?.size
        imageView.image = image
        // A sharper rendition of the same photo keeps the zoom; a different shape is laid out again.
        if !ZoomPolicy.isZoomed(zoomScale) || previousSize.map({ !Self.sameAspect($0, image?.size) }) ?? true {
            setZoomScale(ZoomPolicy.minimum, animated: false)
            layoutImage()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laidOutBounds {
            laidOutBounds = bounds.size
            setZoomScale(ZoomPolicy.minimum, animated: false)
            layoutImage()
        }
    }

    private func layoutImage() {
        let fitted = ZoomPolicy.fittedSize(image: imageView.image?.size ?? .zero, in: bounds.size)
        imageView.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
        centerContent()
        updateAccessibilityValue()
    }

    private func centerContent() {
        let horizontal = max(0, (bounds.width - contentSize.width) / 2)
        let vertical = max(0, (bounds.height - contentSize.height) / 2)
        contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        // At fit scale the offset must follow the new insets. Left stale, a rendition with another
        // aspect ratio (thumbnail, preview, final, or the next photo) is drawn off center and then
        // snaps back: the jitter of S07-A21.
        if !ZoomPolicy.isZoomed(zoomScale) {
            contentOffset = CGPoint(x: -horizontal, y: -vertical)
        }
    }

    private static func sameAspect(_ lhs: CGSize, _ rhs: CGSize?) -> Bool {
        guard let rhs, lhs.height > 0, rhs.height > 0 else { return false }
        return abs(lhs.width / lhs.height - rhs.width / rhs.height) < 0.01
    }

    /// Reports fit-scale one-finger swipes. A pinch, a zoom or a system cancellation cancels the swipe.
    @objc private func handleSwipe(_ recognizer: UIPanGestureRecognizer) {
        // Window coordinates: the view itself moves and tilts with a left drag (S07-A05), so its own
        // coordinate space would feed the movement back into the translation.
        let point = recognizer.translation(in: nil)
        let translation = CGSize(width: point.x, height: point.y)
        let pinching = pinchGestureRecognizer.map { $0.state == .began || $0.state == .changed } ?? false
        switch recognizer.state {
        case .began, .changed:
            if ZoomPolicy.isZoomed(zoomScale) || pinching || recognizer.numberOfTouches > 1 {
                recognizer.state = .cancelled
                return
            }
            swipe.changed(translation)
        case .ended:
            if ZoomPolicy.isZoomed(zoomScale) || pinching {
                swipe.cancelled()
            } else {
                swipe.ended(translation)
            }
        case .cancelled, .failed:
            swipe.cancelled()
        default:
            break
        }
    }

    private func reportZoom() {
        let zoomed = ZoomPolicy.isZoomed(zoomScale)
        guard zoomed != reportedZoomed else { return }
        reportedZoomed = zoomed
        let handler = swipe.zoomChanged
        // Outside SwiftUI's update pass.
        DispatchQueue.main.async { handler(zoomed) }
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        let target = ZoomPolicy.doubleTapTarget(from: zoomScale)
        let animated = ZoomPolicy.animatesZoom(reduceMotion: UIAccessibility.isReduceMotionEnabled)
        if !ZoomPolicy.isZoomed(target) {
            setZoomScale(ZoomPolicy.minimum, animated: animated)
            return
        }
        let point = recognizer.location(in: imageView)
        let size = CGSize(width: bounds.width / target, height: bounds.height / target)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
            animated: animated)
    }

    @objc private func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
        // Zoomed, a tap does nothing (owner decision, S07 r3).
        let x = recognizer.location(in: self).x - contentOffset.x
        guard navigates, recognizer.state == .ended, !ZoomPolicy.isZoomed(zoomScale),
            let tap = NavigationTap.zone(x: x, width: bounds.width)
        else { return }
        swipe.tapped(tap)
    }

    private func updateAccessibilityValue() {
        let percent = Int((zoomScale * 100).rounded())
        let zoom = L10n.format("viewer.zoom", percent)
        accessibilityValue = position.isEmpty ? zoom : "\(position), \(zoom)"
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        updateAccessibilityValue()
        reportZoom()
    }
}

/// Lets the swipe start only at fit scale and run alongside the scroll view's pan, never a pinch.
/// A separate delegate, so the scroll view's own recognizers keep UIKit's behavior.
private final class SwipeGate: NSObject, UIGestureRecognizerDelegate {
    weak var scrollView: UIScrollView?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let scrollView else { return false }
        return !ZoomPolicy.isZoomed(scrollView.zoomScale)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        other !== scrollView?.pinchGestureRecognizer
    }
}
