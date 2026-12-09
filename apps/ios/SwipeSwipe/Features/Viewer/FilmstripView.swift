import SwiftUI
import UIKit

/// The bottom filmstrip (S02-A02, P06). Press and drag: the strip follows the finger and the centered
/// item previews in the viewer; lifting selects it; a system cancellation restores the selection.
/// A tap without dragging selects the tapped item. Only nearby cells exist, so any library size works.
/// Thumbnails of queued photos carry a small red dot, keyed by asset ID (S07-A13).
struct FilmstripView: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    @ObservedObject var viewer: ViewerStore
    @ObservedObject var gallery: GalleryStore
    @ObservedObject var pending: PendingStore
    @ObservedObject var actions: ActionStore
    let position: String

    private static let height: CGFloat = 64
    private static let cellSide: CGFloat = 42
    /// The queued dot's diameter, in points (S07-A13).
    /// The side of the queued trash mark and the Favorite heart (S07-A23), in points.
    static let markSide: CGFloat = 12

    /// The strip's VoiceOver value: the position, plus "Queued for deletion" while the photo it is on
    /// is queued (S07-A13).
    static func accessibilityValue(position: String, shownIsQueued: Bool, shownIsFavorite: Bool = false) -> String {
        var parts = position.isEmpty ? [] : [position]
        if shownIsQueued { parts.append(L10n.string("queue.queued")) }
        if shownIsFavorite { parts.append(L10n.string("thumbnail.state.favorite")) }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let center = viewer.stripPosition
            ZStack(alignment: .topLeading) {
                ForEach(window(width: width, center: center), id: \.id) { item in
                    FilmstripCell(
                        gallery: gallery, id: item.id, highlighted: item.id == viewer.shownID,
                        queued: pending.contains(item.id), favorite: actions.isFavorite(item.id))
                        .frame(width: Self.cellSide, height: Self.cellSide)
                        .position(
                            x: width / 2 + CGFloat(Double(item.index) - center) * FilmstripMath.pitch,
                            y: proxy.size.height / 2)
                }
            }
            .frame(width: width, height: proxy.size.height)
            .clipped()
            .overlay(
                FilmstripTouchView(
                    began: { viewer.beginScrub() },
                    moved: { viewer.moveScrub(itemOffset: FilmstripMath.itemOffset(translation: $0)) },
                    ended: { viewer.endScrub() },
                    tapped: { x in
                        viewer.cancelScrub()
                        if let index = FilmstripMath.index(
                            atX: x, width: width, position: viewer.stripPosition, count: gallery.assets.count)
                        {
                            viewer.selectFromFilmstrip(gallery.assets.id(at: index))
                        }
                    },
                    cancelled: { viewer.cancelScrub() }
                )
            )
        }
        .frame(height: Self.height)
        // The strip's scrub math (FilmstripMath) and its UIKit touch view work in left-to-right
        // points; mirroring only the layout would make dragging move the wrong way (S06-A02, RTL).
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("viewer.filmstrip"))
        .accessibilityValue(
            Text(
                Self.accessibilityValue(
                    position: position, shownIsQueued: viewer.shownID.map { pending.contains($0) } ?? false,
                    shownIsFavorite: viewer.shownID.map { actions.isFavorite($0) } ?? false)))
        .accessibilityIdentifier("viewer.filmstrip")
        .accessibilityAdjustableAction { direction in
            guard let index = viewer.shownIndex else { return }
            let next = direction == .increment ? index + 1 : index - 1
            guard (0..<gallery.assets.count).contains(next) else { return }
            viewer.selectFromFilmstrip(gallery.assets.id(at: next))
        }
    }

    private struct Item: Identifiable {
        let index: Int
        let id: AssetID
    }

    private func window(width: CGFloat, center: Double) -> [Item] {
        let count = gallery.assets.count
        guard count > 0 else { return [] }
        let half = Int((width / 2 / FilmstripMath.pitch).rounded(.up)) + 1
        let middle = FilmstripMath.clampedIndex(center, count: count)
        let lower = max(0, middle - half)
        let upper = min(count - 1, middle + half)
        return (lower...upper).map { Item(index: $0, id: gallery.assets.id(at: $0)) }
    }
}

/// One filmstrip thumbnail. Shares the grid's cache and request limits; not a grid position.
private struct FilmstripCell: View {
    @Environment(\.palette) private var palette
    @ObservedObject var gallery: GalleryStore
    let id: AssetID
    let highlighted: Bool
    /// The photo with this asset ID is in the deletion queue (S07-A13).
    let queued: Bool
    /// A Favorite (S07-A22): a heart in the top-left corner, apart from the queued dot.
    let favorite: Bool

    var body: some View {
        palette.placeholder
            .overlay(thumbnail)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(highlighted ? palette.accent : Color.clear, lineWidth: 2)
            )
            // Above the selection border, inside the cell: the touch areas do not change.
            .overlay(alignment: .topTrailing) {
                if queued {
                    QueuedMark(side: FilmstripView.markSide)
                        .padding(2)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topLeading) {
                if favorite {
                    FavoriteMark(side: FilmstripView.markSide)
                        .padding(2)
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(highlighted ? 1.15 : 1)
            .zIndex(highlighted ? 1 : 0)
            .onAppear { gallery.thumbnailAppeared(id, at: -1) }
            .onDisappear { gallery.thumbnailDisappeared(id) }
    }

    @ViewBuilder private var thumbnail: some View {
        if let image = gallery.image(for: id) {
            Image(uiImage: image).resizable().scaledToFill()
        } else if gallery.phase(for: id) == .unavailable || gallery.phase(for: id) == .failed {
            Image(systemName: "icloud.slash").font(.caption).foregroundColor(palette.secondary)
        }
    }
}

/// Reports press, drag, release, tap and system cancellation explicitly. SwiftUI's DragGesture does
/// not distinguish a cancelled press from a finished one, and S02-A02 needs that difference.
private struct FilmstripTouchView: UIViewRepresentable {
    let began: () -> Void
    let moved: (CGFloat) -> Void
    let ended: () -> Void
    let tapped: (CGFloat) -> Void
    let cancelled: () -> Void

    /// Movement below this, in points, is a tap.
    static let tapSlop: CGFloat = 8

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        press.minimumPressDuration = 0
        press.allowableMovement = .greatestFiniteMagnitude
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject {
        var parent: FilmstripTouchView
        private var start: CGPoint = .zero
        private var dragging = false

        init(_ parent: FilmstripTouchView) { self.parent = parent }

        @objc func handle(_ recognizer: UILongPressGestureRecognizer) {
            let location = recognizer.location(in: recognizer.view)
            switch recognizer.state {
            case .began:
                start = location
                dragging = false
                parent.began()
            case .changed:
                let translation = location.x - start.x
                if !dragging, abs(translation) < FilmstripTouchView.tapSlop { return }
                dragging = true
                parent.moved(translation)
            case .ended:
                if dragging {
                    parent.ended()
                } else {
                    parent.tapped(location.x)
                }
                dragging = false
            case .cancelled, .failed:
                dragging = false
                parent.cancelled()
            default:
                break
            }
        }
    }
}
