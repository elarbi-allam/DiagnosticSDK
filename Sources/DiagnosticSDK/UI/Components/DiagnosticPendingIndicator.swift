import SwiftUI
import UIKit

struct DiagnosticPendingIndicator: UIViewRepresentable {

    func makeUIView(context: Context) -> UIActivityIndicatorView {
        let activityIndicator = UIActivityIndicatorView(style: .medium)
        activityIndicator.hidesWhenStopped = false
        activityIndicator.setContentHuggingPriority(.required, for: .horizontal)
        activityIndicator.setContentHuggingPriority(.required, for: .vertical)
        activityIndicator.startAnimating()
        return activityIndicator
    }

    func updateUIView(_ activityIndicator: UIActivityIndicatorView, context: Context) {
        if !activityIndicator.isAnimating {
            activityIndicator.startAnimating()
        }
    }
}
