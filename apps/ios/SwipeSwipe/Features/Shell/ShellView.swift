import SwiftUI

/// Offline welcome surface for S00: a localized title and an honest status line.
struct ShellView: View {
    var content: ShellContent = .welcome

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Text(LocalizedStringKey(content.titleKey))
                    .font(.largeTitle.weight(.bold))
                    .foregroundColor(Theme.title)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("shell.title")
                Text(LocalizedStringKey(content.subtitleKey))
                    .font(.body)
                    .foregroundColor(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("shell.subtitle")
            }
            .padding(24)
        }
    }
}

struct ShellView_Previews: PreviewProvider {
    static var previews: some View {
        ShellView().preferredColorScheme(.dark)
    }
}
