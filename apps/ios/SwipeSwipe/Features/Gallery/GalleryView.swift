import SwiftUI

/// The authorized image grid with limited-access management, the unavailable filter
/// (S01-A03, S01-A04, S01-A05), date sort and opening the viewer (S02), queued marks, the queue
/// badge and the after-queueing setting (S04), largest first with size captions and the Progress
/// screen (S05), the side menu button, the labelled sort menu and the one-line header counts (S07).
struct GalleryView: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    @Environment(\.palette) private var palette
    @ObservedObject var store: GalleryStore
    let viewer: ViewerStore
    @ObservedObject var actions: ActionStore
    @ObservedObject var pending: PendingStore
    let storage: StorageStore
    let insights: InsightsStore
    /// Opens the side menu (S07-A10).
    let openMenu: () -> Void

    private static let columnCount = 4
    private static let spacing: CGFloat = 2
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            header
            StorageBanner(storage: storage)
            ActionFailureBanner(actions: actions)
            sizeStatus
            similarityStatus
            content
        }
    }

    /// The first layout that fits (S07-A09, S07-A36): menu button and title at the left, then Progress, queue,
    /// Filters and Sort at the right; one row with exact counts, one row with compact counts, then the controls
    /// on a second row (always at accessibility text sizes, S06-A02). Counts never wrap, and every control keeps
    /// its 44 pt target and VoiceOver name. Spacing is tight so the row fits an iPhone 13 (390 pt) with a
    /// three-digit queue, also with the Ukrainian title.
    private var header: some View {
        Group {
            if typeSize.isAccessibilitySize {
                stackedHeader
            } else {
                ViewThatFits(in: .horizontal) {
                    singleRowHeader(compact: false)
                    singleRowHeader(compact: true)
                    stackedHeader
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
    }

    /// Queue, Filters and Sort sit edge to edge; each keeps its own 44 pt target (S07-A39).
    private static let controlSpacing: CGFloat = 0

    /// The menu button at the far left with the title beside it (S07-A36).
    private var leading: some View {
        // A 2 pt gap between the menu button and the title (S07-A39).
        HStack(spacing: 2) {
            MenuButton(action: openMenu)
            title
        }
    }

    private func singleRowHeader(compact: Bool) -> some View {
        HStack(spacing: 0) {
            leading
            Spacer(minLength: 4)
            HStack(spacing: Self.controlSpacing) { headerControls(compact: compact) }
        }
    }

    private var stackedHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            leading
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Self.controlSpacing) {
                    headerControls(compact: false)
                    Spacer(minLength: 0)
                }
                HStack(spacing: Self.controlSpacing) {
                    headerControls(compact: true)
                    Spacer(minLength: 0)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Self.controlSpacing) { headerControls(compact: true) }
                }
            }
        }
    }

    private var title: some View {
        Text("gallery.title")
            .font(.title2.weight(.bold))
            .foregroundColor(palette.title)
            .lineLimit(1)
            .fixedSize()
            .accessibilityAddTraits(.isHeader)
    }

    /// Progress, Filters, Sort, then the trash with its queue count (S07-A58).
    @ViewBuilder private func headerControls(compact: Bool) -> some View {
        ProgressButton(gallery: store, compact: compact)
        filtersMenu
        sortMenu
        QueueBadgeButton(pending: pending, compact: compact)
        if store.isLimited {
            Button {
                store.manageSelection()
            } label: {
                Text("gallery.manageSelection").frame(minHeight: 44)
            }
            .foregroundColor(palette.accent)
            .accessibilityIdentifier("gallery.manageSelection")
        }
    }

    /// A menu row: a checkmark next to the active option (S07-A32).
    private func option(_ key: String, active: Bool) -> some View {
        Group {
            if active {
                Label(LocalizedStringKey(key), systemImage: "checkmark")
            } else {
                Text(LocalizedStringKey(key))
            }
        }
    }

    /// Filters (S07-A32): Media Type, Grouping while Screenshots is chosen, and Availability while unavailable
    /// photos exist. Each section checks its own active option.
    private var filtersMenu: some View {
        Menu {
            Section("filters.media") {
                ForEach(MediaFilter.allCases, id: \.self) { media in
                    Button {
                        store.setMedia(media, anchor: viewer.selectedID)
                    } label: {
                        option(media.titleKey, active: store.presentation.media == media)
                    }
                    .accessibilityIdentifier("filters.media.\(media.rawValue)")
                }
            }
            if store.presentation.media == .screenshots {
                Section("filters.grouping") {
                    ForEach(Grouping.allCases, id: \.self) { grouping in
                        Button {
                            store.setGrouping(grouping, anchor: viewer.selectedID)
                        } label: {
                            option(grouping.titleKey, active: store.presentation.grouping == grouping)
                        }
                        .accessibilityIdentifier("filters.grouping.\(grouping.rawValue)")
                    }
                }
            }
            if !store.unavailableIDs.isEmpty || store.filter == .unavailable {
                Section("filters.availability") {
                    Button {
                        store.filter = .all
                    } label: {
                        option("filters.availability.all", active: store.filter == .all)
                    }
                    .accessibilityIdentifier("filters.availability.all")
                    Button {
                        store.filter = .unavailable
                    } label: {
                        option("filters.availability.unavailable", active: store.filter == .unavailable)
                    }
                    .accessibilityIdentifier("filters.availability.unavailable")
                }
            }
        } label: {
            // Icon only (S07-A58): the menu marks the active options; a non-default filter fills and tints the icon.
            Image(systemName: filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundColor(filtersActive ? palette.accent : palette.accentAlt)
        .accessibilityLabel(Text("gallery.filters"))
        .accessibilityAddTraits(filtersActive ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label("gallery.filters", systemImage: "line.3.horizontal.decrease.circle")
        }
        .accessibilityIdentifier("gallery.filters")
        .accessibilityValue(Text(filtersValue))
    }

    private var filtersActive: Bool { store.presentation.media != .all || store.filter == .unavailable }

    /// "Screenshots, By Similarity" and so on, for VoiceOver and UI tests.
    private var filtersValue: String {
        var parts = [L10n.string(store.presentation.media.titleKey)]
        if store.presentation.media == .screenshots {
            parts.append(L10n.string(store.presentation.grouping.titleKey))
        }
        if store.filter == .unavailable {
            parts.append(L10n.string("filters.availability.unavailable"))
        }
        return parts.joined(separator: ", ")
    }

    private var sortValueKey: String {
        store.isGrouped ? store.presentation.groupOrder.titleKey : store.sort.titleKey
    }

    private var sortMenu: some View {
        Menu {
            // Photo sort in the flat grid, group sort while grouped (S07-A32); each remembered on its own.
            if store.isGrouped {
                Section("sort.groupHeader") {
                    ForEach(GroupOrder.allCases, id: \.self) { order in
                        Button {
                            store.setGroupOrder(order, anchor: viewer.selectedID)
                        } label: {
                            option(order.titleKey, active: order == store.presentation.groupOrder)
                        }
                        .accessibilityIdentifier("sort.group.\(order.rawValue)")
                    }
                }
            } else {
                Section("sort.header") {
                    ForEach(DisplayOrder.allCases, id: \.self) { order in
                        Button {
                            store.setSort(order, anchor: viewer.selectedID)
                        } label: {
                            option(order.titleKey, active: order == store.sort)
                        }
                        .accessibilityIdentifier("sort.\(order.rawValue)")
                    }
                }
            }
            // After Queueing moved to Settings (S07-A40).
        } label: {
            // While a slow sort is arranged, a small inline loader takes the glyph's place; the grid stays (S07-A69).
            ZStack {
                if store.isSorting {
                    ProgressView()
                        .tint(palette.accent)
                        .accessibilityIdentifier("gallery.sorting")
                } else {
                    Label("gallery.sort", systemImage: "arrow.up.arrow.down")
                        .labelStyle(.iconOnly)
                        .font(.title3.weight(.semibold))
                }
            }
            .frame(width: 44, height: 44)
        }
        .foregroundColor(palette.accent)
        .accessibilityLabel(Text("gallery.sort"))
        .accessibilityIdentifier("gallery.sort")
        .accessibilityValue(
            store.isSorting
                ? Text("gallery.sorting") : Text(LocalizedStringKey(sortValueKey)))
    }

    @ViewBuilder private var content: some View {
        if store.filter == .unavailable {
            unavailableList
        } else {
            switch store.content {
            case .loading:
                ProgressView().tint(palette.title).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .empty where store.presentation.media == .screenshots:
                message("gallery.noScreenshots", id: "gallery.noScreenshots")
            case .empty:
                message(store.isLimited ? "gallery.empty.limited" : "gallery.empty", id: "gallery.empty")
            case .allUnavailable:
                VStack(spacing: 16) {
                    message("gallery.allUnavailable", id: "gallery.allUnavailable")
                    Button("gallery.retryAll") { store.retryAllUnavailable() }
                        .foregroundColor(palette.accent)
                        .accessibilityIdentifier("gallery.retryAll")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .items:
                grid
            }
        }
    }

    private var grid: some View {
        GeometryReader { proxy in
            let side = cellSide(width: proxy.size.width)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: Self.spacing) {
                        if let groups = store.groups {
                            // One section per group, in the group order (S07-A33).
                            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                                Section {
                                    ForEach(group.range, id: \.self) { index in cell(index) }
                                } header: {
                                    GroupHeader(group: group)
                                }
                            }
                        } else {
                            ForEach(0..<store.assets.count, id: \.self) { index in cell(index) }
                        }
                    }
                }
                .accessibilityIdentifier("gallery.grid")
                .onAppear {
                    configure(side: side)
                    // Coming back from the viewer: bring the active photo into view.
                    if let target = store.scrollTarget {
                        DispatchQueue.main.async { scroll(reader, to: target.id) }
                    }
                }
                .onChange(of: side) { configure(side: $0) }
                .onChange(of: store.scrollTarget) { target in
                    if let target { scroll(reader, to: target.id) }
                }
            }
        }
    }

    private func cell(_ index: Int) -> some View {
        let id = store.assets.id(at: index)
        return ThumbnailCell(
            store: store, id: id, index: index, isQueued: pending.contains(id),
            isFavorite: actions.isFavorite(id),
            size: showsSizes ? .some(store.size(of: id)) : nil
        ) {
            viewer.open(id)
        }
        .id(id)
    }

    /// Size captions belong to the flat Largest First view only.
    private var showsSizes: Bool { store.sort.usesSizes && !store.isGrouped }

    /// By Similarity is comparing screenshots (S07-A35): they show flat meanwhile.
    @ViewBuilder private var similarityStatus: some View {
        if let progress = store.similarityProgress, store.filter == .all {
            HStack(spacing: 8) {
                ProgressView().tint(palette.secondary)
                Text(L10n.format("gallery.comparing", L10n.number(progress.done), L10n.number(progress.total)))
                    .font(.footnote)
                    .foregroundColor(palette.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gallery.comparing")
        }
    }

    /// Estimates still arriving for largest first (S05-A02).
    @ViewBuilder private var sizeStatus: some View {
        if showsSizes, store.sizesPending > 0 {
            HStack(spacing: 8) {
                ProgressView().tint(palette.secondary)
                Text(L10n.format("gallery.sizesPending", store.sizesPending))
                    .font(.footnote)
                    .foregroundColor(palette.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gallery.sizesPending")
        }
    }

    /// Scrolls by grid index, the identity the lazy grid knows before a cell exists.
    private func scroll(_ reader: ScrollViewProxy, to id: AssetID) {
        guard let index = store.assets.index(of: id) else { return }
        reader.scrollTo(index, anchor: .center)
    }

    private var unavailableList: some View {
        Group {
            if store.shownUnavailableIDs.isEmpty {
                message("gallery.filter.none", id: "gallery.filter.none")
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("gallery.filter.explanation")
                                .font(.footnote)
                                .foregroundColor(palette.secondary)
                                .padding(.horizontal, 16)
                            LazyVGrid(columns: columns, spacing: Self.spacing) {
                                ForEach(store.shownUnavailableIDs, id: \.self) { id in
                                    // Not a grid position: excluded from preheat windows.
                                    ThumbnailCell(store: store, id: id, index: -1) { viewer.open(id) }
                                }
                            }
                        }
                    }
                    .accessibilityIdentifier("gallery.unavailableGrid")
                    // Back from the viewer: the filter stays and the shown photo comes into view (S07-A03).
                    .onAppear {
                        if let target = store.scrollTarget, store.unavailableIDs.contains(target.id) {
                            DispatchQueue.main.async { reader.scrollTo(target.id, anchor: .center) }
                        }
                    }
                    .onChange(of: store.scrollTarget) { target in
                        if let target, store.unavailableIDs.contains(target.id) {
                            reader.scrollTo(target.id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: Self.columnCount)
    }

    private func cellSide(width: CGFloat) -> CGFloat {
        let gaps = Self.spacing * CGFloat(Self.columnCount - 1)
        return max(1, (width - gaps) / CGFloat(Self.columnCount))
    }

    private func configure(side: CGFloat) {
        let pixels = Int((side * displayScale).rounded(.up))
        store.configureGrid(cellPixelSize: PixelSize(width: pixels, height: pixels))
    }

    private func message(_ key: String, id: String) -> some View {
        Text(LocalizedStringKey(key))
            .font(.body)
            .foregroundColor(palette.secondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier(id)
    }
}

/// One square thumbnail. Requests on appear and cancels on disappear; never downloads.
struct ThumbnailCell: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    @Environment(\.palette) private var palette
    @ObservedObject var store: GalleryStore
    let id: AssetID
    let index: Int
    var isQueued = false
    /// A Favorite in Photos, or the app's latest change (S07-A22).
    var isFavorite = false
    /// Shown only in largest first: `.some(nil)` while the estimate is read, `.some(.unknown)` as
    /// "Size unknown" (S05-A02).
    var size: ByteEstimate?? = nil
    var open: (() -> Void)?

    var body: some View {
        palette.placeholder
            .aspectRatio(1, contentMode: .fit)
            .overlay(overlay)
            .overlay(alignment: .topTrailing) {
                if isQueued {
                    QueuedMark(side: 20)
                        .padding(4)
                        .accessibilityIdentifier("thumbnail.queued")
                }
            }
            .overlay(alignment: .topLeading) {
                // Favorite (S07-A22): the top-left corner, apart from the deletion marker.
                if isFavorite {
                    FavoriteMark(side: 20)
                        .padding(4)
                        .accessibilityIdentifier("thumbnail.favorite")
                }
            }
            .overlay(alignment: .bottomLeading) { sizeCaption }
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture { open?() }
            .accessibilityAddTraits(.isButton)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("gallery.thumbnail")
            .accessibilityLabel(Text(accessibilityLabelText))
            .accessibilityValue(Text(accessibilityValueText))
            .onAppear { store.thumbnailAppeared(id, at: index) }
            .onDisappear { store.thumbnailDisappeared(id) }
    }

    @ViewBuilder private var sizeCaption: some View {
        if case let .some(estimate) = size, let text = Self.sizeText(estimate) {
            Text(text)
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(palette.title)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(palette.background.opacity(0.8)))
                .padding(3)
                .accessibilityIdentifier("thumbnail.size")
        }
    }

    /// "2.4 MB", "Size unknown", or nothing while the estimate is still being read.
    static func sizeText(_ estimate: ByteEstimate?) -> String? {
        switch estimate {
        case let .known(bytes)?: return ByteText.text(bytes)
        case .unknown?: return L10n.string("thumbnail.size.unknown")
        case nil: return nil
        }
    }

    @ViewBuilder private var overlay: some View {
        switch store.phase(for: id) {
        case .preview, .localFinal:
            if let image = store.image(for: id) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .accessibilityHidden(true)
            }
        case .unavailable:
            retry(systemImage: "icloud.slash")
        case .failed:
            retry(systemImage: "exclamationmark.triangle")
        case .unknown, .requesting:
            EmptyView()
        }
    }

    private func retry(systemImage: String) -> some View {
        Button {
            store.retry(id)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.title3)
                Text("thumbnail.retry").font(.caption2)
            }
            .foregroundColor(palette.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityIdentifier("thumbnail.retry")
    }

    /// The photo's date when known, else "Photo" (S06-A02: every thumbnail has a name).
    private var accessibilityLabelText: String {
        if index >= 0, let date = ViewerDate.text(for: store.assets.date(at: index)) { return date }
        return L10n.string("viewer.image")
    }

    /// The state, then the size while Largest First is shown.
    private var accessibilityValueText: String {
        var state = L10n.string(isQueued ? "thumbnail.state.queued" : accessibilityKey)
        if isFavorite { state += ", " + L10n.string("thumbnail.state.favorite") }
        guard case let .some(estimate) = size, let sizeText = Self.sizeText(estimate) else { return state }
        return "\(state), \(sizeText)"
    }

    private var accessibilityKey: String {
        switch store.phase(for: id) {
        case .preview, .localFinal: return "thumbnail.state.loaded"
        case .unavailable: return "thumbnail.state.unavailable"
        case .failed: return "thumbnail.state.failed"
        case .unknown, .requesting: return "thumbnail.state.loading"
        }
    }
}

extension AdvanceDirection {
    var titleKey: String {
        switch self {
        case .previous: return "settings.afterQueue.previous"
        case .next: return "settings.afterQueue.next"
        }
    }
}

extension MediaFilter {
    var titleKey: String {
        switch self {
        case .all: return "filters.media.all"
        case .screenshots: return "filters.media.screenshots"
        }
    }
}

extension Grouping {
    var titleKey: String {
        switch self {
        case .off: return "filters.grouping.off"
        case .session: return "filters.grouping.session"
        case .similarity: return "filters.grouping.similarity"
        }
    }
}

extension GroupOrder {
    var titleKey: String {
        switch self {
        case .largestFirst: return "sort.group.largest"
        case .newestFirst: return "sort.group.newest"
        }
    }
}

extension DisplayOrder {
    var titleKey: String {
        switch self {
        case .newestFirst: return "sort.newest"
        case .oldestFirst: return "sort.oldest"
        case .largestFirst: return "sort.largest"
        case .smallestFirst: return "sort.smallest"
        }
    }
}

/// A group's section header (S07-A33): its kind or date and time range, and how many screenshots it holds.
struct GroupHeader: View {
    /// Redraws with the chosen language (S07-A60).
    @Environment(\.locale) private var locale
    let group: AssetGroup
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(palette.title)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(L10n.format("gallery.group.count", group.count))
                .font(.footnote)
                .foregroundColor(palette.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.background)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("gallery.group")
    }

    private var title: String {
        switch group.kind {
        case .similar: return L10n.string("gallery.group.similar")
        case .notCompared: return L10n.string("gallery.group.notCompared")
        case .session:
            guard let oldest = group.oldest, let newest = group.newest else {
                return L10n.string("gallery.group.undated")
            }
            return Self.formatter.string(from: oldest, to: newest)
        }
    }

    private static let formatter: DateIntervalFormatter = {
        let formatter = DateIntervalFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
