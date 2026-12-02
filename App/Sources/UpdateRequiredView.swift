import SwiftUI

struct UpdateRequiredView: View {
    let minVersion: String?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "arrow.down.app")
                .font(.system(size: 56))
                .foregroundStyle(.tint)

            Text(NSLocalizedString("update.title", comment: ""))
                .font(.title.bold())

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
