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

            Text(AppLocalization.string("update.title"))
                .font(.title.bold())
                .accessibilityAddTraits(.isHeader)

            Text(AppLocalization.string("update.message"))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let minVersion {
                Text(String(format: AppLocalization.string("update.min_version"), minVersion))
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(32)
        .interactiveDismissDisabled(true)
    }
}
