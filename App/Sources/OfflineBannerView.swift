import SwiftUI

struct OfflineBannerView: View {
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(NSLocalizedString("offline.banner", comment: ""))
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer()
            Button(NSLocalizedString("offline.retry", comment: ""), action: onRetry)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.orange.opacity(0.14))
        .background(KorgiTheme.background.opacity(0.75))
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}
