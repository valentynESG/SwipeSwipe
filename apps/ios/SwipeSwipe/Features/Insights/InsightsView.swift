import SwiftUI

/// The number of photos in the current view (filters and scope applied) beside a chart icon; not a button
/// (S07-A63). Compact ("23K") when the header is tight; VoiceOver reads the exact count (S07-A09).
struct ProgressButton: View {
    @ObservedObject var gallery: GalleryStore
    var compact = false
    @Environment(\.palette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "chart.bar")
            Text(HeaderCount.text(gallery.assets.count, compact: compact, locale: locale))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 2)
        .frame(minWidth: 44, minHeight: 44)
        .foregroundColor(palette.accent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.format("progress.count", gallery.assets.count, locale: locale)))
        .accessibilityIdentifier("progress.button")
    }
}

/// Settings › Photos Shown (S07-A62, S05-A01): all photos or the newest N.
struct ScopeSection: View {
    @ObservedObject var insights: InsightsStore
    @ObservedObject var gallery: GalleryStore
    @State private var latestSelected = false
    @FocusState private var inputFocused: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            Picker("progress.scope", selection: $latestSelected) {
                Text("progress.scope.all").tag(false)
                Text("progress.scope.latest").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("progress.scope")
            .onChange(of: latestSelected) { latest in
                if !latest { insights.showAll() } else { inputFocused = true }
            }
            if latestSelected {
                HStack {
                    TextField("progress.scope.placeholder", text: $insights.scopeInput)
                        .keyboardType(.numberPad)
                        .focused($inputFocused)
                        .submitLabel(.done)
                        .onSubmit { insights.applyLatest() }
                        .accessibilityIdentifier("progress.scope.input")
                    Button("progress.scope.apply") {
                        if insights.applyLatest() { inputFocused = false }
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(Theme.accent)
                    .accessibilityIdentifier("progress.scope.apply")
                }
                if insights.scopeInputRejected {
                    Text("progress.scope.invalid")
                        .font(.footnote)
                        .foregroundColor(Theme.accentAlt)
                        .accessibilityIdentifier("progress.scope.invalid")
                }
            }
            Text(
                L10n.format(
                    "progress.scope.showing", L10n.number(gallery.assets.count, locale: locale),
                    L10n.number(max(gallery.availableCount, gallery.assets.count), locale: locale), locale: locale))
            .foregroundColor(Theme.secondary)
            .accessibilityIdentifier("progress.scope.showing")
            if insights.isClamped {
                Text("progress.scope.clamped")
                    .font(.footnote)
                    .foregroundColor(Theme.secondary)
                    .accessibilityIdentifier("progress.scope.clamped")
            }
        } header: {
            Text("progress.scope")
        }
        .listRowBackground(Theme.placeholder)
        .onAppear {
            insights.syncInput()
            latestSelected = insights.isLatest
        }
    }
}

/// The lifetime totals of confirmed deletions (S05-A06): the count, the estimated size of the known
/// sizes, and how many sizes are unknown. Shown in Progress and in Settings > Statistics (S07-A08).
struct DeletionTotalsRows: View {
    let totals: DeletionTotals
    /// "progress" or "settings.statistics": identifiers are `<prefix>.deleted`, `.estimate`, `.unknownSizes`.
    let idPrefix: String

    var body: some View {
        HStack {
            Text("progress.deleted").foregroundColor(Theme.title)
            Spacer()
            Text(totals.deletedCount, format: .number)
                .foregroundColor(Theme.title)
                .monospacedDigit()
                .accessibilityIdentifier("\(idPrefix).deleted")
        }
        .accessibilityElement(children: .combine)
        HStack {
            Text("progress.estimate").foregroundColor(Theme.title)
            Spacer()
            Text(Self.estimateText(totals))
                .foregroundColor(Theme.title)
                .monospacedDigit()
                .accessibilityIdentifier("\(idPrefix).estimate")
        }
        if totals.unknownSizeCount > 0 {
            Text(L10n.format("progress.unknownSizes", totals.unknownSizeCount))
                .font(.footnote)
                .foregroundColor(Theme.secondary)
                .accessibilityIdentifier("\(idPrefix).unknownSizes")
        }
    }

    /// "About 12 MB" from known sizes only; "0 KB" with no confirmed deletion (S07-A51); "Unknown" when deletions
    /// exist but no size is known.
    static func estimateText(_ totals: DeletionTotals) -> String {
        if totals.deletedCount == 0 { return ByteText.text(0) }
        guard totals.knownSizeCount > 0 else {
            return L10n.string("progress.estimate.none")
        }
        return L10n.format("progress.estimate.value", ByteText.text(totals.knownBytes))
    }
}
