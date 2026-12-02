import SwiftUI
import UIKit

struct CopiedToastView: View {
    var body: some View {
        Text(verbatim: "Copied")
            .font(.subheadline.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(Color(.systemGreen).opacity(0.92))
            )
            .shadow(color: .black.opacity(0.2), radius: 6, x: 0, y: 2)
    }
}

struct FullScreenSheetActionsModifier: ViewModifier {
    let copiedText: String
    let copyAccessibilityLabel: String
    let onSearch: (() -> Void)?
    let onDone: () -> Void

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbar {
                copyItem.sharedBackgroundVisibility(.hidden)
                trailingItems
            }
        } else {
            content.toolbar {
                copyItem
                trailingItems
            }
        }
    }

    private var copyItem: some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            DiagnosticCopyButton(text: copiedText)
                .accessibilityLabel(verbatim: copyAccessibilityLabel)
        }
    }

    private var trailingItems: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            if let onSearch {
                Button(action: onSearch) {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel(verbatim: "Search")
            }
            Button(verbatim: "Done", action: onDone)
                .font(.body.weight(.semibold))
        }
    }
}
