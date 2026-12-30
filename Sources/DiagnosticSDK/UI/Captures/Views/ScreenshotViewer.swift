import QuickLook
import SwiftUI

struct ScreenshotViewer: UIViewControllerRepresentable {
    let item: ScreenshotViewerItem
    let onEdit: () -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(screenshots: item.screenshots, onEdit: onEdit, onClose: onClose)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let previewController = QLPreviewController()
        previewController.dataSource = context.coordinator
        previewController.delegate = context.coordinator
        previewController.currentPreviewItemIndex = item.initialIndex
        previewController.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: context.coordinator,
            action: #selector(Coordinator.close)
        )
        return UINavigationController(rootViewController: previewController)
    }

    func updateUIViewController(_ navigationController: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        private let previewItems: [ScreenshotPreviewItem]
        private let onEdit: () -> Void
        private let onClose: () -> Void

        init(screenshots: [CapturedScreenshot], onEdit: @escaping () -> Void, onClose: @escaping () -> Void) {
            self.previewItems = screenshots.map(ScreenshotPreviewItem.init)
            self.onEdit = onEdit
            self.onClose = onClose
        }

        @objc func close() {
            onClose()
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            previewItems.count
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            previewItems[index]
        }

        func previewController(_ controller: QLPreviewController, editingModeFor previewItem: QLPreviewItem) -> QLPreviewItemEditingMode {
            .updateContents
        }

        func previewController(_ controller: QLPreviewController, didUpdateContentsOf previewItem: QLPreviewItem) {
            onEdit()
        }
    }
}

private final class ScreenshotPreviewItem: NSObject, QLPreviewItem {
    let previewItemURL: URL?
    let previewItemTitle: String?

    init(screenshot: CapturedScreenshot) {
        previewItemURL = screenshot.fileURL
        previewItemTitle = screenshot.title
    }
}
