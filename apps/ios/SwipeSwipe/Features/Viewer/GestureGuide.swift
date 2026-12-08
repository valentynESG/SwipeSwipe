import SwiftUI

/// The first-use gesture guide (S07-A14) and the tap hint (S07-A15). Decides what each separate viewer
/// opening shows and saves the dismissals locally.
@MainActor
final class GuideStore: ObservableObject {
    @Published private(set) var showsGuide = false
    @Published private(set) var showsTapHint = false
    private(set) var dismissals: GuideDismissals

    private let storage: GuideStoring?
    private var isViewerOpen = false
    /// Tells the stores to ignore input while the guide is open.
    var onBlockingChanged: ((Bool) -> Void)?

    init(storage: GuideStoring?) {
        self.storage = storage
        dismissals = storage?.loadGuideDismissals() ?? GuideDismissals()
    }

    /// Shows nothing and saves nothing: the gesture practice teaches instead (S07-A17).
    static func inactive() -> GuideStore {
        let store = GuideStore(storage: nil)
        store.dismissals = GuideDismissals(guide: true, tapHint: true)
        return store
    }

    /// One separate opening of the viewer. The guide comes first; the tap hint only on a later opening.
    func viewerOpened() {
        guard !isViewerOpen else { return }
        isViewerOpen = true
        if !dismissals.guide {
            setGuide(true)
        } else {
            showsTapHint = !dismissals.tapHint
        }
    }

    /// The viewer closed. Anything not dismissed shows again on a later opening.
    func viewerClosed() {
        guard isViewerOpen else { return }
        isViewerOpen = false
        setGuide(false)
        showsTapHint = false
    }

    /// "Got it": back to the same photo; saved, so the guide stays dismissed after a restart.
    func dismissGuide() {
        guard showsGuide else { return }
        dismissals.guide = true
        storage?.saveGuideDismissals(dismissals)
        setGuide(false)
    }

    func dismissTapHint() {
        guard showsTapHint else { return }
        dismissals.tapHint = true
        storage?.saveGuideDismissals(dismissals)
        showsTapHint = false
    }

    /// Settings › Show gesture guide: the guide on the next photo opened, the tap hint after it.
    func reset() {
        dismissals = GuideDismissals()
        storage?.saveGuideDismissals(dismissals)
    }

    /// The store opened late (Try Again after a failed migration): read what was saved.
    func reload() {
        guard let storage, !showsGuide else { return }
        dismissals = storage.loadGuideDismissals()
    }

    private func setGuide(_ shown: Bool) {
        guard showsGuide != shown else { return }
        showsGuide = shown
        onBlockingChanged?(shown)
    }
}

/// One direction of the guide, with the viewer's own symbols and colors.
enum GuideDirection: CaseIterable {
    case up
    case down
    case left
    case right

    var titleKey: LocalizedStringKey {
        switch self {
        case .up: return "guide.favorite"
        case .down: return "guide.back"
        case .left: return "guide.queue"
        case .right: return "guide.skip"
        }
    }

    /// The action bar's symbols (heart, trash, arrow.right); down is a neutral arrow.
    var symbol: String {
        switch self {
        case .up: return ActionBar.symbol(.favorite, active: false)
        case .down: return "arrow.down"
        case .left: return ActionBar.symbol(.queue, active: false)
        case .right: return ActionBar.symbol(.skip, active: false)
        }
    }

    /// The action bar's accents (S07-A27), on the hint's own dark backing.
    func color(_ palette: Palette) -> Color {
        switch self {
        case .up: return palette.accent
        case .down: return palette.titleOnDark
        case .left: return palette.danger
        case .right: return palette.accentAlt
        }
    }

    /// The one brief movement when the guide appears.
    var nudge: CGSize {
        switch self {
        case .up: return CGSize(width: 0, height: -12)
        case .down: return CGSize(width: 0, height: 12)
        case .left: return CGSize(width: -12, height: 0)
        case .right: return CGSize(width: 12, height: 0)
        }
    }
}

/// The four hints inside the photo area, over the slightly dimmed photo. Visual only: VoiceOver reads
/// the overlay's description instead.
struct GestureGuideHints: View {
    let reduceMotion: Bool
    @Environment(\.palette) private var palette
    @State private var nudged = false

    var body: some View {
        GeometryReader { proxy in
            let side = max(88, proxy.size.width * 0.3)
            ZStack {
                Color.black.opacity(0.35)
                VStack(spacing: 0) {
                    Spacer(minLength: 12)
                    hint(.up, maxWidth: proxy.size.width * 0.6)
                    Spacer(minLength: 8)
                    Spacer(minLength: 8)
                    hint(.down, maxWidth: proxy.size.width * 0.6)
                    Spacer(minLength: 12)
                }
                HStack(spacing: 0) {
                    hint(.left, maxWidth: side)
                    Spacer(minLength: 8)
                    hint(.right, maxWidth: side)
                }
                .padding(.horizontal, 8)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // Large text stays inside the photo area.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            // One brief directional movement; none with Reduce Motion.
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.35)) { nudged = true }
            try? await Task.sleep(nanoseconds: 350_000_000)
            withAnimation(.easeIn(duration: 0.3)) { nudged = false }
        }
    }

    private func hint(_ direction: GuideDirection, maxWidth: CGFloat) -> some View {
        VStack(spacing: 6) {
            Image(systemName: direction.symbol)
                .font(.title2.weight(.semibold))
                .foregroundColor(direction.color(palette))
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.black.opacity(0.7)))
                .offset(nudged ? direction.nudge : .zero)
            Text(direction.titleKey)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(direction.color(palette))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.black.opacity(0.7)))
        }
        .frame(maxWidth: maxWidth)
        .accessibilityIdentifier("guide.hint.\(direction)")
    }
}

/// Covers the whole viewer while the guide is open: it takes every touch, so nothing underneath can
/// queue or move a photo, and holds the single "Got it" button above the bottom safe area.
struct GestureGuideOverlay: View {
    let dismiss: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack(alignment: .bottom) {
            // Nearly transparent, so the photo and the hints stay visible; still hit-tested.
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0))
                .accessibilityElement()
                .accessibilityLabel(Text("guide.accessibility"))
                .accessibilityIdentifier("guide.overlay")
            Button(action: dismiss) {
                Text("guide.gotIt")
                    .font(.headline)
                    .foregroundColor(.black)
                    .padding(.horizontal, 32)
                    .frame(minWidth: 160, minHeight: 50)
                    .background(Capsule().fill(palette.accent))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 16)
            .accessibilityIdentifier("guide.gotIt")
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// The tap hint above the filmstrip (S07-A15). Only its close button dismisses it.
struct TapHintBanner: View {
    let dismiss: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.tap")
                .accessibilityHidden(true)
            Text("tapHint.text")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text("tapHint.accessibility"))
                .accessibilityIdentifier("tapHint.text")
            Spacer(minLength: 4)
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("tapHint.close"))
            .accessibilityIdentifier("tapHint.close")
        }
        .foregroundColor(palette.title)
        .padding(.leading, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(palette.placeholder))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tapHint")
    }
}
