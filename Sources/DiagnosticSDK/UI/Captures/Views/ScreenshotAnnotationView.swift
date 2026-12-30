import SwiftUI

struct ScreenshotAnnotationView: UIViewControllerRepresentable {
    let screenshot: CapturedScreenshot
    let onSave: (UIImage) -> Void
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: ScreenshotAnnotationViewController(
            imageURL: screenshot.fileURL,
            onSave: onSave,
            onClose: onClose
        ))
    }

    func updateUIViewController(_ navigationController: UINavigationController, context: Context) {}
}
