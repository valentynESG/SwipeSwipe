import SwiftUI

/// Opens the Progress screen from the grid header: the remaining count of the current scope, on one
/// line, compact ("23K") when the header is tight; VoiceOver always reads the exact count (S07-A09).
struct ProgressButton: View {
    @ObservedObject var insights: InsightsStore
    var compact = false
    @Environment(\.palette) private var palette
    @Environment(\.locale) private var locale

    var body: some View {
        Button {
            insights.present()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chart.bar")
                Text(HeaderCount.text(insights.progress.remaining, compact: compact, locale: locale))
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 4)
            .frame(minWidth: 44, minHeight: 44)
        }
        .foregroundColor(palette.accent)
        .accessibilityLabel(
            Text(L10n.format("progress.button", insights.progress.remaining)))
        .accessibilityIdentifier("progress.button")
    }
}

/// Review progress, the latest-N scope, Review again and deletion totals (S05).
struct InsightsView: View {
    @ObservedObject var insights: InsightsStore
    @ObservedObject var gallery: GalleryStore
    @ObservedObject var pending: PendingStore
    @State private var latestSelected = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationView {
            Form {
                scopeSection
                progressSection
                totalsSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(Text("progress.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("progress.done") { insights.isPresented = false }
                        .foregroundColor(Theme.accent)
                        .accessibilityIdentifier("progress.done")
                }
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(.dark)
        .onAppear { latestSelected = insights.isLatest }
        .accessibilityIdentifier("progress.screen")
    }

    // MARK: Scope (S05-A01)

    private var scopeSection: some View {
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
                    "progress.scope.showing", L10n.number(insights.progress.inScope),
                    L10n.number(insights.progress.available)))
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
    }

    // MARK: Progress (S05-A03, S05-A04)

    private var progressSection: some View {
        Section {
            row("progress.remaining", insights.progress.remaining, id: "progress.remaining")
            if insights.progress.unverified > 0 {
                Text(L10n.format("progress.unverified", insights.progress.unverified))
                .font(.footnote)
                .foregroundColor(Theme.secondary)
                .accessibilityIdentifier("progress.unverified")
            }
            row("progress.reviewed", insights.progress.reviewed, id: "progress.reviewed")
            row("progress.queued", insights.progress.queued, id: "progress.queued")
            row("progress.unavailable", insights.progress.unavailable, id: "progress.unavailable")
            Button {
                insights.reviewAgain()
            } label: {
                Label("progress.reviewAgain", systemImage: "arrow.counterclockwise")
            }
            .foregroundColor(Theme.accent)
            .disabled(!insights.canReviewAgain)
            .accessibilityIdentifier("progress.reviewAgain")
        } header: {
            Text("progress.section.progress")
        } footer: {
            Text("progress.footer.progress").foregroundColor(Theme.secondary)
        }
        .listRowBackground(Theme.placeholder)
    }

    // MARK: Totals (S05-A06)

    private var totalsSection: some View {
        Section {
            DeletionTotalsRows(totals: pending.totals, idPrefix: "progress")
        } header: {
            Text("progress.section.deleted")
        } footer: {
            Text("progress.footer.deleted").foregroundColor(Theme.secondary)
        }
        .listRowBackground(Theme.placeholder)
    }

    private func row(_ key: LocalizedStringKey, _ value: Int, id: String) -> some View {
        HStack {
            Text(key).foregroundColor(Theme.title)
            Spacer()
            Text(value, format: .number)
                .foregroundColor(Theme.title)
                .monospacedDigit()
                .accessibilityIdentifier(id)
        }
        .accessibilityElement(children: .combine)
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

    /// "About 12 MB" from known sizes only, or "Unknown" when no size is known.
    static func estimateText(_ totals: DeletionTotals) -> String {
        guard totals.knownSizeCount > 0 else {
            return NSLocalizedString("progress.estimate.none", comment: "No known size")
        }
        return L10n.format("progress.estimate.value", ByteText.text(totals.knownBytes))
    }
}
