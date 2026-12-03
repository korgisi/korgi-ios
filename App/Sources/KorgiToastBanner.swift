import Foundation
import SwiftUI

struct KorgiToast: Equatable {
    let id = UUID()
    let message: String
    let systemImage: String?
}

/// Brief floating frosted-glass capsule toast banner for lightweight feedback
/// (bookmark toggles, copy confirmation, deleted source chat notices).
struct KorgiToastBanner: View {
    let message: String
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
            }
            Text(message)
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
        .accessibilityElement(children: .combine)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}
