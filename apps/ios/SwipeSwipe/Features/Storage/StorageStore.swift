import SwiftUI

/// The local store's condition, with Try Again after a failed migration (docs/ARCHITECTURE.md:
/// "preserve original and surface retry on failure"). The original store is never reset or replaced
/// by an unverified copy. Until it opens, progress is not saved and actions explain that they failed.
@MainActor
final class StorageStore: ObservableObject {
    @Published private(set) var condition: StoreCondition

    /// Runs once the store opens after a retry, so the app reads the saved state again.
    var onRecovered: (() -> Void)?

    private let health: LocalStoreHealth

    init(health: LocalStoreHealth) {
        self.health = health
        condition = health.condition
    }

    /// Only a failed migration is recoverable here. An unreadable store keeps the S02 behavior: the
    /// app runs on defaults and leaves the file alone.
    var showsMigrationError: Bool { condition == .migrationFailed }

    func retry() {
        guard condition == .migrationFailed else { return }
        condition = health.retryOpen()
        if condition == .ready { onRecovered?() }
    }
}

/// Explains a failed migration and offers Try Again.
struct StorageBanner: View {
    @Environment(\.palette) private var palette
    @ObservedObject var storage: StorageStore

    var body: some View {
        if storage.showsMigrationError {
            HStack(spacing: 12) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .foregroundColor(palette.accentAlt)
                    .accessibilityHidden(true)
                Text("storage.migrationFailed")
                    .font(.footnote)
                    .foregroundColor(palette.title)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("storage.message")
                Spacer(minLength: 0)
                Button("action.retry") { storage.retry() }
                    .foregroundColor(palette.accent)
                    .accessibilityIdentifier("storage.retry")
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(palette.placeholder))
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }
}
