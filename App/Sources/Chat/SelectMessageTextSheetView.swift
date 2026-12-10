import SwiftUI
import UIKit

/// Modal sheet displaying a message's plain text in a native selectable `UITextView`
/// so users can drag handles to select and copy any substring.
struct SelectMessageTextSheetView: View {
    let text: String
    var onCopyAll: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SelectableMessageTextView(text: text)
                .background(KorgiTheme.background)
                .navigationTitle(NSLocalizedString("chat.select_text.title", comment: ""))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let onCopyAll {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(NSLocalizedString("chat.select_text.copy_all", comment: "")) {
                                onCopyAll()
                                dismiss()
                            }
                            .accessibilityIdentifier("chat.select_text.copy_all")
                        }
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button(NSLocalizedString("common.close", comment: "")) {
                            dismiss()
                        }
                        .accessibilityIdentifier("chat.select_text.close")
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct SelectableMessageTextView: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isScrollEnabled = true
        textView.backgroundColor = .clear
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = .label
        textView.dataDetectorTypes = []
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        textView.textContainer.lineFragmentPadding = 0
        textView.text = text
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text {
            uiView.text = text
        }
    }
}
