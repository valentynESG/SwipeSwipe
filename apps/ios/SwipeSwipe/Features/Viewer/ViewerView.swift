import SwiftUI

/// The viewer (S02, S07-A03): a top bar with Back, Undo, the date and the queue badge; the aspect-fit
/// zoomable photo; one row of icon actions showing the photo's state (S07-A11); the filmstrip directly
/// below. Swipes: left queues, right skips, up favorites, down returns to the grid; a tap on the left or
/// right half shows the previous or next photo (S07-A04). Every gesture moves the card (S07-A05).
struct ViewerView: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    @Environment(\.palette) private var palette
    @ObservedObject var viewer: ViewerStore
    @ObservedObject var gallery: GalleryStore
    @ObservedObject var actions: ActionStore
    @ObservedObject var pending: PendingStore
    @ObservedObject var storage: StorageStore
    @ObservedObject var guide: GuideStore
    /// The gesture practice's Done, shown in place of Back (S07-A17).
    var done: (() -> Void)?
    /// Drawn over the photo area, above the photo; the practice instruction (S07-A17).
    var photoOverlay: AnyView?
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            VStack(spacing: 0) {
                topBar
                StorageBanner(storage: storage)
                // Size left, date right, above the photo (S07-A66).
                MetadataRow(
                    size: viewer.shownID.map { actions.size(of: $0) } ?? nil,
                    date: viewer.shownDateText)
                photoArea
                ActionFailureBanner(actions: actions)
                    .padding(.vertical, 4)
                ActionBar(
                    actions: actions, viewer: viewer,
                    isFavorite: viewer.shownID.map { actions.isFavorite($0) } ?? false,
                    isQueued: viewer.shownID.map { pending.contains($0) } ?? false)
                if guide.showsTapHint {
                    TapHintBanner { guide.dismissTapHint() }
                }
                FilmstripView(
                    viewer: viewer, gallery: gallery, pending: pending, actions: actions, position: positionText)
                    .padding(.bottom, 8)
            }
        }
        // The gesture guide covers the whole viewer and takes every touch until "Got it" (S07-A14).
        .overlay {
            if guide.showsGuide {
                GestureGuideOverlay { guide.dismissGuide() }
            }
        }
        // A new viewer starts at fit scale, even if the previous one closed while zoomed.
        .onAppear {
            actions.setZoomed(false)
            guide.viewerOpened()
        }
        .onDisappear { guide.viewerClosed() }
        // The size for the metadata row, read once per photo from Photos metadata (S07-A41).
        .task(id: viewer.shownID) {
            if let id = viewer.shownID { await actions.loadSize(for: id)?.value }
        }
    }

    // MARK: Photo and card (S07-A05)

    private var photoArea: some View {
        GeometryReader { area in
            let size = area.size
            ZStack {
                revealed
                ZoomableImageView(
                    image: viewer.shownImage,
                    identity: viewer.shownID,
                    label: L10n.string("viewer.image"),
                    position: positionText,
                    swipe: ZoomableImageView.SwipeHandlers(
                        changed: { actions.swipeChanged(translation: $0) },
                        ended: { actions.swipeEnded(translation: $0) },
                        cancelled: { actions.swipeCancelled() },
                        zoomChanged: { actions.setZoomed($0) },
                        tapped: { actions.navigate($0) })
                )
                .offset(cardOffset(in: size))
                .rotationEffect(.degrees(reduceMotion ? 0 : actions.card.tilt(width: size.width)), anchor: .bottom)
                .scaleEffect(reduceMotion ? 1 : actions.card.scale(height: size.height))
                .opacity(reduceMotion && actions.card.isLeaving ? 0 : 1)
                .animation(cardAnimation, value: actions.card)
                status
                FavoriteAcknowledgement(isShown: actions.favoriteAcknowledged, reduceMotion: reduceMotion)
                SwipeHintView(hint: actions.swipeHint)
                if guide.showsGuide {
                    GestureGuideHints(reduceMotion: reduceMotion)
                }
                photoOverlay
            }
            .frame(width: size.width, height: size.height)
            .onAppear { configure(size) }
            .onChange(of: size) { configure($0) }
            // The arriving photo is laid out at its edge first; then it slides in (S07-A05).
            .onChange(of: actions.card) { card in
                if case .arriving = card { DispatchQueue.main.async { actions.settleArrival() } }
            }
        }
        // The leaving card may cross the bars; the photo itself stays aspect-fit inside this area.
        .zIndex(1)
    }

    /// With Reduce Motion the card does not travel: a drag shows only the hint, an exit fades.
    private func cardOffset(in size: CGSize) -> CGSize {
        reduceMotion ? .zero : actions.card.offset(in: size)
    }

    /// The photo the current drag or exit would show next, from the shared thumbnail cache.
    @ViewBuilder private var revealed: some View {
        if !reduceMotion, let next = actions.revealedNextID {
            RevealedPhoto(gallery: gallery, id: next)
                .id(next)
                .accessibilityHidden(true)
        }
    }

    private var cardAnimation: Animation? {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        switch actions.card {
        case .rest(animated: true): return .spring(response: 0.32, dampingFraction: 0.78)
        case .rest(animated: false), .arriving: return nil
        case .dragging: return .interactiveSpring()
        case .leaving: return .easeIn(duration: CardMotion.exitDuration)
        }
    }

    // MARK: Top bar (S07-A03)

    /// Back, Undo, the grid button, the photo's state and the queue badge; the date is in the metadata row
    /// under the photo (S07-A41). Review Again always has its own row.
    private var topBar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if let done {
                    Button(action: done) {
                        Text("practice.done")
                            .font(.headline)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .foregroundColor(palette.accent)
                    .accessibilityIdentifier("practice.done")
                } else {
                    backButton
                }
                undoButton
                Spacer(minLength: 4)
                stateMark
                QueueBadgeButton(pending: pending)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 2)
        .background(palette.background.ignoresSafeArea(edges: .top))
        .zIndex(2)
    }

    private var backButton: some View {
        Button {
            viewer.close()
        } label: {
            Label("viewer.close", systemImage: "chevron.backward")
                .labelStyle(.iconOnly)
                .font(.title3.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .foregroundColor(palette.title)
        .accessibilityShowsLargeContentViewer {
            Label("viewer.close", systemImage: "chevron.backward")
        }
        .accessibilityIdentifier("viewer.close")
    }

    private var undoButton: some View {
        Button {
            actions.undo()
        } label: {
            Label("action.undo", systemImage: "arrow.uturn.backward")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(minWidth: 44, minHeight: 44)
        }
        .foregroundColor(palette.title)
        .disabled(!actions.canUndo)
        .opacity(actions.canUndo ? 1 : 0.4)
        .accessibilityShowsLargeContentViewer {
            Label("action.undo", systemImage: "arrow.uturn.backward")
        }
        .accessibilityIdentifier("action.undo")
    }

    @ViewBuilder private var stateMark: some View {
        if let id = viewer.shownID, pending.contains(id) {
            Image(systemName: "trash.circle.fill")
                .foregroundColor(palette.danger)
                .accessibilityLabel(Text("queue.queued"))
                .accessibilityIdentifier("viewer.queued")
        }
    }

    @ViewBuilder private var status: some View {
        if viewer.shownImage == nil {
            switch viewer.viewerPhase {
            case .unavailable:
                statusMessage("viewer.unavailable", systemImage: "icloud.slash")
            case .failed:
                statusMessage("viewer.failed", systemImage: "exclamationmark.triangle")
            default:
                ProgressView().tint(palette.title)
            }
        }
    }

    private func statusMessage(_ key: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.title2)
            Text(LocalizedStringKey(key)).font(.body).multilineTextAlignment(.center)
        }
        .foregroundColor(palette.secondary)
        .padding(32)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("viewer.status")
    }

    private var positionText: String {
        guard let index = viewer.shownIndex else { return "" }
        return L10n.format("viewer.position", L10n.number(index + 1), L10n.number(gallery.assets.count))
    }

    private func configure(_ size: CGSize) {
        viewer.configureViewer(
            pixelSize: PixelSize(
                width: Int((size.width * displayScale).rounded(.up)),
                height: Int((size.height * displayScale).rounded(.up))))
    }
}

/// The next photo's cached thumbnail, aspect-fit, shown under the moving card (S07-A05). It registers
/// as a visible non-grid cell, so it is requested if missing and stays offline.
private struct RevealedPhoto: View {
    @ObservedObject var gallery: GalleryStore
    let id: AssetID

    var body: some View {
        Group {
            if let image = gallery.image(for: id) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { gallery.thumbnailAppeared(id, at: -1) }
        .onDisappear { gallery.thumbnailDisappeared(id) }
    }
}

/// A heart over the photo while an accepted Favorite is applied (S07-A05). Decorative: the button's
/// filled state and VoiceOver carry the outcome.
private struct FavoriteAcknowledgement: View {
    let isShown: Bool
    let reduceMotion: Bool
    @Environment(\.palette) private var palette

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 88, weight: .bold))
            .foregroundColor(palette.accent)
            .shadow(color: .black.opacity(0.4), radius: 8)
            .scaleEffect(isShown || reduceMotion ? 1 : 0.4)
            .opacity(isShown ? 0.95 : 0)
            .animation(
                reduceMotion ? .linear(duration: 0.1) : .spring(response: 0.3, dampingFraction: 0.6), value: isShown)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// One row between the photo and the actions (S07-A41): the estimated file size at the left, the capture date at
/// the right. At accessibility text sizes the two stack. The size comes from Photos metadata only.
struct MetadataRow: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    /// `nil` while it is read; `.unknown` reads "Unknown size".
    let size: ByteEstimate?
    let date: String?
    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(sizeText ?? " ")
                .monospacedDigit()
                .accessibilityHidden(sizeText == nil)
                .accessibilityIdentifier("viewer.size")
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if let date {
                Text(date)
                    .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                    .accessibilityIdentifier("viewer.date")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundColor(palette.title)
        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    var sizeText: String? { Self.text(size) }

    static func text(_ size: ByteEstimate?) -> String? {
        switch size {
        case let .known(bytes)?: return ByteText.text(bytes)
        case .unknown?: return L10n.string("viewer.size.unknown")
        case nil: return nil
        }
    }
}
