import SwiftUI

/// Explanation, denial recovery, restriction and unsupported states (S01-A01, S01-A02). Help opens the
/// gesture practice, which needs no Photos access (S07-A16).
struct AccessView: View {
    @Environment(\.palette) private var palette
    @ObservedObject var store: GalleryStore
    var openHelp: (() -> Void)?

    var body: some View {
        VStack(spacing: 20) {
            Text("shell.title")
                .font(.largeTitle.weight(.bold))
                .foregroundColor(palette.title)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("shell.title")
            Text(LocalizedStringKey(messageKey))
                .font(.body)
                .foregroundColor(palette.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("access.message")
            action
            if let openHelp, store.screen != .requesting {
                Button(action: openHelp) {
                    Label("access.help", systemImage: "questionmark.circle")
                        .frame(minHeight: 44)
                }
                .foregroundColor(palette.accent)
                .accessibilityIdentifier("access.help")
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var messageKey: String {
        switch store.screen {
        case .explain, .requesting, .gallery: return "access.explain"
        case .denied: return "access.denied"
        case .restricted: return "access.restricted"
        case .unsupported: return "access.unsupported"
        }
    }

    @ViewBuilder private var action: some View {
        switch store.screen {
        case .explain:
            Button {
                Task { await store.requestAccess() }
            } label: {
                Text("access.continue").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("access.continue")
        case .requesting:
            ProgressView().tint(palette.title)
        case .denied:
            Button {
                store.openSettings()
            } label: {
                Text("access.openSettings").frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("access.openSettings")
        case .restricted, .unsupported, .gallery:
            EmptyView()
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundColor(Theme.backgroundRGB.color)
            .padding(.vertical, 14)
            .padding(.horizontal, 20)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.75 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
