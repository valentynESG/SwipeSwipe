import SwiftUI

/// Profile (S07-A30, S07-A31, S07-A37): a pushed page with the on-demand photo storage estimate, then the
/// Analytics link and, at the bottom, Reset App Data. Keeps the fixed dark theme, as Settings does.
struct ProfileView: View {
    @ObservedObject var profile: ProfileStore
    @ObservedObject var gallery: GalleryStore
    /// Observed so the reset button follows Photos mutations as they start and end.
    @ObservedObject var actions: ActionStore
    @ObservedObject var pending: PendingStore
    /// Back to the gallery after a reset.
    let didReset: () -> Void
    @State private var confirmingReset = false

    var body: some View {
        List {
            storageSection
            if case let .finished(breakdown) = profile.estimate, !breakdown.largest.isEmpty {
                largestSection(breakdown)
            }
            analyticsSection
            resetSection
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("menu.profile"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(Text("profile.reset.title"), isPresented: $confirmingReset) {
            Button("profile.reset.confirm", role: .destructive) {
                if profile.reset() { didReset() }
            }
            .accessibilityIdentifier("profile.reset.confirm")
            Button("profile.reset.cancel", role: .cancel) {}
                .accessibilityIdentifier("profile.reset.cancel")
        } message: {
            Text("profile.reset.message")
        }
        .alert(
            Text("profile.reset.failed"),
            isPresented: Binding(get: { profile.resetFailed }, set: { if !$0 { profile.dismissResetFailure() } })
        ) {
            Button("action.dismiss", role: .cancel) { profile.dismissResetFailure() }
        }
        .accessibilityIdentifier("profile.screen")
    }

    // MARK: Storage estimate (S07-A30)

    private var storageSection: some View {
        Section {
            switch profile.estimate {
            case .notStarted:
                Button {
                    profile.startEstimate()
                } label: {
                    Label("profile.storage.start", systemImage: "internaldrive")
                        .foregroundColor(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!profile.canEstimate)
                .accessibilityIdentifier("profile.storage.start")
            case let .running(done, total):
                HStack(spacing: 12) {
                    ProgressView().tint(Theme.title)
                    Text(progressText(done: done, total: total))
                        .foregroundColor(Theme.title)
                        .monospacedDigit()
                        .accessibilityIdentifier("profile.storage.progress")
                    Spacer(minLength: 0)
                    Button("profile.storage.cancel") { profile.cancelEstimate() }
                        .foregroundColor(Theme.accent)
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("profile.storage.cancel")
                }
                .frame(minHeight: 44)
            case let .finished(breakdown):
                totalRow("profile.storage.total", bytes: breakdown.knownBytes, count: breakdown.photoCount, id: "total")
                    .font(.body.weight(.semibold))
                totalRow(
                    "profile.storage.screenshots", bytes: breakdown.screenshots.knownBytes,
                    count: breakdown.screenshots.count, id: "screenshots")
                totalRow(
                    "profile.storage.other", bytes: breakdown.otherPhotos.knownBytes,
                    count: breakdown.otherPhotos.count, id: "other")
                HStack {
                    Text("profile.storage.unknown").foregroundColor(Theme.title)
                    Spacer()
                    Text(breakdown.unknownCount, format: .number)
                        .foregroundColor(Theme.title)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("profile.storage.unknown")
                Button {
                    profile.startEstimate()
                } label: {
                    Label("profile.storage.recalculate", systemImage: "arrow.clockwise")
                        .foregroundColor(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("profile.storage.recalculate")
            }
        } header: {
            Text("profile.storage.section")
        } footer: {
            Text("profile.storage.footer").foregroundColor(Theme.secondary)
        }
        .listRowBackground(Theme.placeholder)
    }

    private func totalRow(_ titleKey: LocalizedStringKey, bytes: Int64, count: Int, id: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titleKey).foregroundColor(Theme.title)
                Text(L10n.format("profile.storage.photos", count))
                    .font(.footnote)
                    .foregroundColor(Theme.secondary)
            }
            Spacer()
            Text(L10n.format("progress.estimate.value", ByteText.text(bytes)))
                .foregroundColor(Theme.title)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("profile.storage.\(id)")
    }

    private func progressText(done: Int, total: Int) -> String {
        guard total > 0 else { return NSLocalizedString("profile.storage.counting", comment: "Counting photos") }
        return L10n.format("profile.storage.progress", L10n.number(done), L10n.number(total))
    }

    private func largestSection(_ breakdown: StorageBreakdown) -> some View {
        Section {
            ForEach(breakdown.largest, id: \.id) { item in
                HStack(spacing: 12) {
                    // The existing offline thumbnail; a placeholder when the photo is not on this device.
                    ThumbnailCell(store: gallery, id: item.id, index: -1)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .allowsHitTesting(false)
                    Spacer(minLength: 0)
                    Text(L10n.format("progress.estimate.value", ByteText.text(item.bytes)))
                        .foregroundColor(Theme.title)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    Text(L10n.format("profile.largest.item", ByteText.text(item.bytes))))
                .accessibilityIdentifier("profile.largest.row")
            }
        } header: {
            Text("profile.largest.section")
        } footer: {
            Text("profile.largest.footer").foregroundColor(Theme.secondary)
        }
        .listRowBackground(Theme.placeholder)
    }

    // MARK: Analytics (S07-A37)

    /// Pushes the existing Analytics page onto the gallery's stack: its Back returns here.
    private var analyticsSection: some View {
        Section {
            NavigationLink(value: MenuDestination.analytics) {
                Label("menu.analytics", systemImage: MenuDestination.analytics.symbol)
                    .foregroundColor(Theme.title)
                    .frame(minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("profile.analytics")
        }
        .listRowBackground(Theme.placeholder)
    }

    // MARK: Reset App Data (S07-A31)

    private var resetSection: some View {
        Section {
            Button(role: .destructive) {
                confirmingReset = true
            } label: {
                Label("profile.reset.button", systemImage: "arrow.counterclockwise")
                    .foregroundColor(profile.canReset ? Theme.danger : Theme.secondary.opacity(0.5))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .disabled(!profile.canReset)
            .accessibilityIdentifier("profile.reset")
        } footer: {
            Text(profile.isMutationInFlight ? "profile.reset.busy" : "profile.reset.footer")
                .foregroundColor(Theme.secondary)
                .accessibilityIdentifier("profile.reset.footer")
        }
        .listRowBackground(Theme.placeholder)
    }
}
