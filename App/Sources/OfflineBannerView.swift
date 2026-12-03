import SwiftUI

struct OfflineBannerView: View {
    let onRetry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(AppLocalization.string("offline.banner"))
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer()
            Button(AppLocalization.string("offline.retry"), action: onRetry)
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.orange.opacity(0.12))
    }
}
