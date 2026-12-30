import SwiftUI
import UIKit

struct DiagnosticActivityView: UIViewControllerRepresentable {
    let activityItems: [Any]
    var onShared: () -> Void = {}
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let activityController = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        activityController.completionWithItemsHandler = { _, isCompleted, _, _ in
            if isCompleted {
                onShared()
            }
        }
        return activityController
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
