import SwiftUI

struct UpdateRequiredView: View {
    let minVersion: String?
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 56

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "arrow.down.app")
                .font(.system(size: iconSize))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            Text(NSLocalizedString("update.title", comment: ""))
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)

            Text(NSLocalizedString("update.message", comment: ""))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let minVersion {
                Text(String(format: NSLocalizedString("update.min_version", comment: ""), minVersion))
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(32)
        .interactiveDismissDisabled(true)
    }
}
