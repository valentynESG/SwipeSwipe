import SwiftUI

/// The queue count; opens the review screen (S04-A01, D01).
struct QueueBadgeButton: View {
    @ObservedObject var pending: PendingStore
    var compact = false
    @Environment(\.palette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        if pending.count > 0 {
            Button {
                pending.present()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "trash")
                    Text(HeaderCount.text(pending.count, compact: compact, locale: locale))
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
                .padding(.horizontal, 4)
                .frame(minWidth: 44, minHeight: 44)
            }
            .foregroundColor(palette.danger)
            .accessibilityLabel(Text(L10n.format("queue.badge", L10n.number(pending.count))))
            .accessibilityIdentifier("queue.badge")
        }
    }
}

/// Review the queue, remove rows, and delete the selected photos through Photos (S04-A02 to S04-A05).
struct PendingView: View {
    /// The fixed dark theme with the chosen Delete accent (S07-A27).
    @Environment(\.palette) private var palette
    @ObservedObject var pending: PendingStore
    @ObservedObject var gallery: GalleryStore
    /// The full-screen preview of one queued photo (S07-A28); new for each presentation of the screen.
    @StateObject private var preview: QueuePreviewStore
    /// The pushed preview. The list stays underneath, so Back finds it at the same scroll position.
    @State private var path: [AssetID] = []

    init(pending: PendingStore, gallery: GalleryStore, loader: RenditionLoader) {
        _pending = ObservedObject(wrappedValue: pending)
        _gallery = ObservedObject(wrappedValue: gallery)
        _preview = StateObject(wrappedValue: QueuePreviewStore(loader: loader))
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                messages
                if pending.queued.isEmpty {
                    Text("queue.empty")
                        .font(.body)
                        .foregroundColor(Theme.secondary)
                        .multilineTextAlignment(.center)
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityIdentifier("queue.empty")
                } else {
                    // Rows are separated by spacing only (S07-A07).
                    List {
                        ForEach(pending.queued, id: \.assetID) { entry in
                            row(entry)
                                .listRowBackground(Theme.background)
                                .listRowSeparator(.hidden)
                                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 8))
                        }
                    }
                    .listStyle(.plain)
                    .accessibilityIdentifier("queue.list")
                }
                footer
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(Text("queue.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("queue.done") { pending.isPresented = false }
                        .foregroundColor(Theme.accent)
                        .disabled(!pending.isIdle)
                        .accessibilityIdentifier("queue.done")
                }
            }
            .navigationDestination(for: AssetID.self) { id in
                // The trash button toggles the selection and pops back to the same list position (S07-A29).
                QueuePhotoPreview(id: id, preview: preview, pending: pending, gallery: gallery) {
                    path.removeAll { $0 == id }
                }
            }
        }
        // A row that leaves the queue closes its preview (S07-A28).
        .onChange(of: pending.queuedIDs) { ids in
            path.removeAll { !ids.contains($0) }
        }
        // Photos is answering: the screen stays until it does.
        .interactiveDismissDisabled(!pending.isIdle)
        .preferredColorScheme(.dark)
    }

    /// Thumbnail, reasons, then Remove from queue and the selection checkbox at the far right (S07-A07).
    /// The two buttons are independent: the checkbox only changes the next batch; the minus only takes the
    /// row out of the queue, keeping the photo in Photos.
    private func row(_ entry: PendingEntry) -> some View {
        let id = entry.assetID
        let selectable = pending.isSelectable(id)
        let selected = pending.selection.contains(id)
        return HStack(spacing: 12) {
            Group {
                // Only photos Photos just confirmed as accessible show media (S05-A05).
                if pending.isAccessible(id) {
                    // A tap opens this exact photo full screen (S07-A28).
                    ThumbnailCell(store: gallery, id: id, index: -1, open: { path.append(id) })
                        .accessibilityHint(Text("queue.open.hint"))
                } else {
                    Theme.placeholder.overlay(Image(systemName: "photo").foregroundColor(Theme.secondary))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                if let reason = reasonKey(entry) {
                    Text(LocalizedStringKey(reason))
                        .font(.footnote)
                        .foregroundColor(Theme.accentAlt)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("queue.reason")
                }
                if pending.status(of: id) == .deletable(isLive: true) {
                    Text("queue.live").font(.caption).foregroundColor(Theme.secondary)
                }
            }
            Spacer(minLength: 0)
            Button {
                pending.removeRow(id)
            } label: {
                Image(systemName: "minus.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundColor(Theme.secondary)
            .disabled(!pending.isIdle)
            .accessibilityLabel(Text("queue.remove"))
            .accessibilityShowsLargeContentViewer {
                Label("queue.remove", systemImage: "minus.circle")
            }
            .accessibilityIdentifier("queue.remove")
            Button {
                pending.toggleSelection(id)
            } label: {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundColor(selectable ? palette.danger : Theme.secondary.opacity(0.4))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(!selectable || !pending.isIdle)
            .accessibilityLabel(Text("queue.select"))
            .accessibilityValue(Text(selected ? "queue.selected" : "queue.notSelected"))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("queue.select")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("queue.row")
    }

    private func reasonKey(_ entry: PendingEntry) -> String? {
        switch pending.status(of: entry.assetID) {
        case .readOnly?: return "queue.reason.readOnly"
        case .missing?: return entry.interrupted ? "queue.reason.interruptedMissing" : "queue.reason.missing"
        case .deletable?, nil: return entry.interrupted ? "queue.reason.interrupted" : nil
        }
    }

    @ViewBuilder private var messages: some View {
        if let failure = pending.failure {
            HStack(spacing: 12) {
                Text(LocalizedStringKey(Self.messageKey(failure.problem)))
                    .font(.footnote)
                    .foregroundColor(Theme.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("queue.message")
                Spacer(minLength: 0)
                if failure.retry != nil {
                    Button("action.retry") { pending.retry() }
                        .foregroundColor(Theme.accent)
                        .disabled(!pending.isIdle)
                        .accessibilityIdentifier("queue.retry")
                }
                Button {
                    pending.dismissFailure()
                } label: {
                    Label("action.dismiss", systemImage: "xmark").labelStyle(.iconOnly)
                }
                .foregroundColor(Theme.secondary)
                .accessibilityIdentifier("queue.dismiss")
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.placeholder))
            .padding(12)
        } else if let deleted = pending.lastDeleted {
            Text(L10n.format("queue.deleted", deleted))
                .font(.footnote)
                .foregroundColor(Theme.title)
                .padding(12)
                .accessibilityIdentifier("queue.deletedMessage")
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if pending.selectionIncludesLive {
                Text("queue.liveWarning")
                    .font(.footnote)
                    .foregroundColor(Theme.accentAlt)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("queue.liveWarning")
            }
            Button {
                pending.deleteSelected()
            } label: {
                HStack {
                    if !pending.isIdle { ProgressView().tint(Theme.title) }
                    Text(L10n.format("queue.deleteSelected", L10n.number(pending.selection.count)))
                        .font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .disabled(!pending.canDelete)
            .accessibilityIdentifier("queue.deleteSelected")
        }
        .padding(16)
    }

    static func messageKey(_ problem: PendingStore.Problem) -> String {
        switch problem {
        case .saveFailed: return "queue.error.save"
        case .accessNeeded: return "action.error.access"
        case .nothingDeletable: return "queue.error.nothingDeletable"
        case .cancelled: return "queue.error.cancelled"
        case .deletionFailed: return "queue.error.failed"
        case .resultNotSaved: return "queue.error.resultNotSaved"
        }
    }
}

/// One queued photo full screen (S07-A28): pushed inside the queue screen with the native Back button,
/// aspect-fit and zoomable, with no swipe actions and no tap navigation. Its single trash button toggles the
/// row's selection, keyed by asset ID, then closes the preview (S07-A29); the photo stays in the queue and
/// nothing is deleted here.
struct QueuePhotoPreview: View {
    let id: AssetID
    @ObservedObject var preview: QueuePreviewStore
    @ObservedObject var pending: PendingStore
    @ObservedObject var gallery: GalleryStore
    /// Pops this preview; the queue below keeps its scroll position.
    let close: () -> Void
    @Environment(\.palette) private var palette
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { area in
                ZStack {
                    ZoomableImageView(
                        image: preview.shownID == id ? preview.image : gallery.image(for: id),
                        identity: id,
                        label: NSLocalizedString("viewer.image", comment: "Viewer image label"),
                        position: "",
                        navigates: false)
                    status
                }
                .frame(width: area.size.width, height: area.size.height)
                .onAppear { load(area.size) }
                .onChange(of: area.size) { load($0) }
            }
            trashButton
                .padding(.vertical, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("queue.preview.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { preview.close(id) }
        .accessibilityIdentifier("queue.preview")
    }

    private var isSelected: Bool { pending.selection.contains(id) }
    private var isEnabled: Bool { pending.isSelectable(id) && pending.isIdle }

    /// Filled when the photo is selected for the next deletion, outlined when not.
    private var trashButton: some View {
        Button {
            // Either direction; a refused toggle (read-only, deletion running) keeps the preview open.
            if pending.toggleSelection(id) { close() }
        } label: {
            Image(systemName: Self.symbol(selected: isSelected))
                .font(.title2.weight(.semibold))
                .frame(width: 56, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundColor(isEnabled ? palette.danger : Theme.secondary.opacity(0.4))
        .disabled(!isEnabled)
        .accessibilityLabel(Text(LocalizedStringKey(Self.labelKey(selected: isSelected))))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label(LocalizedStringKey(Self.labelKey(selected: isSelected)), systemImage: Self.symbol(selected: isSelected))
        }
        .accessibilityIdentifier("queue.preview.trash")
    }

    static func symbol(selected: Bool) -> String { selected ? "trash.fill" : "trash" }
    static func labelKey(selected: Bool) -> String { selected ? "queue.preview.deselect" : "queue.preview.select" }

    @ViewBuilder private var status: some View {
        if preview.shownID == id, preview.image == nil {
            switch preview.phase {
            case .unavailable: message("viewer.unavailable", systemImage: "icloud.slash")
            case .failed: message("viewer.failed", systemImage: "exclamationmark.triangle")
            default: ProgressView().tint(Theme.title)
            }
        }
    }

    private func message(_ key: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.title2)
            Text(LocalizedStringKey(key)).font(.body).multilineTextAlignment(.center)
        }
        .foregroundColor(Theme.secondary)
        .padding(32)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("queue.preview.status")
    }

    private func load(_ size: CGSize) {
        preview.show(
            id,
            pixelSize: PixelSize(
                width: Int((size.width * displayScale).rounded(.up)),
                height: Int((size.height * displayScale).rounded(.up))),
            placeholder: gallery.image(for: id))
    }
}
