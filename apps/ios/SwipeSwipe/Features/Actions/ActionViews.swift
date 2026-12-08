import SwiftUI

/// One compact row of icon-only buttons equivalent to the swipes, in the order Remove (trash),
/// Favorite (heart), Skip (arrow) (S07-A03). They call the same reducer as the swipes and are disabled
/// whenever a swipe would be ignored. Each keeps a VoiceOver name, the Large Content Viewer and a
/// target of at least 44 × 44 pt. Undo is in the viewer's top bar. The trash fills when the shown photo
/// is queued and the heart when it is a Favorite, both at once when both apply (S07-A11).
struct ActionBar: View {
    @Environment(\.palette) private var palette
    @ObservedObject var actions: ActionStore
    @ObservedObject var viewer: ViewerStore
    let isFavorite: Bool
    let isQueued: Bool

    /// The side of each button, in points.
    static let side: CGFloat = 52

    /// The symbol for each button and state: filled when the state applies (S07-A11).
    static func symbol(_ action: ReviewAction, active: Bool) -> String {
        switch action {
        case .queue: return active ? "trash.fill" : "trash"
        case .favorite: return active ? "heart.fill" : "heart"
        case .skip: return "arrow.right"
        }
    }

    var body: some View {
        HStack(spacing: 28) {
            // Outlined: queue and move on. Filled: take it out of the queue and stay (S07-A24).
            button(
                isQueued ? "action.unqueue" : "action.remove.accessibility", action: .queue, active: isQueued,
                id: "action.queue", tint: palette.danger, stateKey: "action.state.queued"
            ) {
                if isQueued {
                    actions.removeShownFromQueue()
                } else {
                    actions.perform(.queue)
                }
            }
            button(
                "action.favorite", action: .favorite, active: isFavorite, id: "action.favorite",
                tint: palette.accent, stateKey: "action.state.favorite"
            ) {
                actions.perform(.favorite)
            }
            .overlay {
                if actions.phase != .idle, !actions.card.isLeaving {
                    ProgressView().tint(palette.title)
                }
            }
            button(
                "action.skip", action: .skip, active: false, id: "action.skip", tint: palette.accentAlt,
                stateKey: nil
            ) {
                actions.perform(.skip)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func button(
        _ name: LocalizedStringKey, action: ReviewAction, active: Bool, id: String, tint: Color, stateKey: String?,
        perform: @escaping () -> Void
    ) -> some View {
        let symbol = Self.symbol(action, active: active)
        return Button(action: perform) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundColor(active ? palette.background : tint)
                .frame(width: Self.side, height: Self.side)
                .background(Circle().fill(active ? tint : tint.opacity(0.16)))
                .overlay(Circle().stroke(tint.opacity(active ? 1 : 0.55), lineWidth: active ? 2 : 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!actions.canAct)
        .opacity(actions.canAct ? 1 : 0.45)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(active ? LocalizedStringKey(stateKey ?? "") : ""))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label(name, systemImage: symbol)
        }
        .accessibilityIdentifier(id)
    }
}

/// A failed action: what happened, Retry when it is safe, and Dismiss.
struct ActionFailureBanner: View {
    @Environment(\.palette) private var palette
    @ObservedObject var actions: ActionStore

    var body: some View {
        if let failure = actions.failure {
            HStack(spacing: 12) {
                Text(LocalizedStringKey(Self.messageKey(failure.problem)))
                    .font(.footnote)
                    .foregroundColor(palette.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("action.message")
                Spacer(minLength: 0)
                if failure.retry != nil {
                    Button("action.retry") { actions.retry() }
                        .foregroundColor(palette.accent)
                        .disabled(actions.phase != .idle)
                        .accessibilityIdentifier("action.retry")
                }
                Button {
                    actions.dismissMessages()
                } label: {
                    Label("action.dismiss", systemImage: "xmark").labelStyle(.iconOnly)
                }
                .foregroundColor(palette.secondary)
                .accessibilityIdentifier("action.dismiss")
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.background.opacity(0.92)))
            .padding(.horizontal, 12)
        }
    }

    static func messageKey(_ problem: ActionStore.Problem) -> String {
        switch problem {
        case .saveFailed: return "action.error.save"
        case .favoriteRejected: return "action.error.favorite"
        case .accessNeeded: return "action.error.access"
        case .photoMissing: return "action.error.missing"
        case .undoConflict: return "action.error.undoConflict"
        case .undoFailed: return "action.error.undo"
        case .undoNotSaved(reviewStillMarked: true): return "action.error.undoNotSaved.reviewed"
        case .undoNotSaved(reviewStillMarked: false): return "action.error.undoNotSaved"
        case .notDeletable: return "action.error.notDeletable"
        }
    }
}

/// Names what a swipe will do once it crosses the threshold (S07-A04); with the text turned off in
/// Settings, only its icon, in the same color and place (S07-A25).
struct SwipeHintView: View {
    let hint: SwipeIntent?
    @Environment(\.palette) private var palette
    @Environment(\.showsSwipeHintText) private var showsText

    var body: some View {
        if let hint {
            Group {
                if showsText {
                    Label(LocalizedStringKey(Self.title(hint)), systemImage: Self.symbol(hint))
                } else {
                    Image(systemName: Self.symbol(hint))
                }
            }
            .font(.title2.weight(.bold))
            .multilineTextAlignment(.center)
            .foregroundColor(Self.color(hint, palette))
            .padding(.horizontal, showsText ? 20 : 16)
            .padding(.vertical, 12)
            .background(Capsule().fill(Color.black.opacity(0.6)))
            .padding(.horizontal, 16)
            .accessibilityHidden(true)
            .accessibilityIdentifier(showsText ? "swipeHint.text" : "swipeHint.icon")
        }
    }

    static func title(_ hint: SwipeIntent) -> String {
        switch hint {
        case .action(.skip): return "action.skip"
        case .action(.favorite): return "action.favorite"
        case .action(.queue): return "action.queue.long"
        case .returnToGrid: return "viewer.close"
        }
    }

    static func symbol(_ hint: SwipeIntent) -> String {
        switch hint {
        case .action(.skip): return "arrow.right"
        case .action(.favorite): return "heart.fill"
        case .action(.queue): return "trash.fill"
        case .returnToGrid: return "square.grid.2x2"
        }
    }

    /// The chosen accents (S07-A27) on the hint's own dark capsule.
    static func color(_ hint: SwipeIntent, _ palette: Palette) -> Color {
        switch hint {
        case .action(.skip): return palette.accentAlt
        case .action(.favorite): return palette.accent
        case .action(.queue): return palette.danger
        case .returnToGrid: return palette.titleOnDark
        }
    }
}

/// Grid feedback after the last unreviewed photo (S03-A05), with Undo while it is available.
struct ReviewNoticeBanner: View {
    @Environment(\.palette) private var palette
    @ObservedObject var actions: ActionStore

    var body: some View {
        VStack(spacing: 8) {
            if let notice = actions.notice {
                message(LocalizedStringKey(Self.key(notice)), id: "review.notice")
            }
            ActionFailureBanner(actions: actions)
        }
    }

    static func key(_ notice: ActionStore.Notice) -> String {
        switch notice {
        case .allReviewed: return "review.allReviewed"
        case .endReached: return "review.endReached"
        case .reviewAgainFinished: return "review.again.finished"
        case .nothingToReviewAgain: return "review.again.nothing"
        }
    }

    private func message(_ key: LocalizedStringKey, id: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill").foregroundColor(palette.accent)
            Text(key)
                .font(.footnote)
                .foregroundColor(palette.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(id)
            Spacer(minLength: 0)
            if actions.canUndo {
                Button("action.undo") { actions.undo() }
                    .foregroundColor(palette.accent)
                    .accessibilityIdentifier("action.undo")
            }
            Button {
                actions.dismissMessages()
            } label: {
                Label("action.dismiss", systemImage: "xmark").labelStyle(.iconOnly)
            }
            .foregroundColor(palette.secondary)
            .accessibilityIdentifier("action.dismiss")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(palette.placeholder))
        .padding(.horizontal, 12)
    }
}

/// The small heart on Favorite thumbnails (S07-A22), in the Favorite accent, on its own dark disc so it
/// reads on any photo.
struct FavoriteMark: View {
    let side: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        ThumbnailMark(symbol: "heart.fill", color: palette.accent, side: side)
    }
}

/// The small trash on queued thumbnails (S07-A23), the heart's twin in the Delete accent.
struct QueuedMark: View {
    let side: CGFloat
    @Environment(\.palette) private var palette

    var body: some View {
        ThumbnailMark(symbol: "trash.fill", color: palette.danger, side: side)
    }
}

private struct ThumbnailMark: View {
    let symbol: String
    let color: Color
    let side: CGFloat

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.55, weight: .bold))
            .foregroundColor(color)
            .frame(width: side, height: side)
            .background(Circle().fill(Color.black.opacity(0.6)))
            .accessibilityHidden(true)
    }
}
