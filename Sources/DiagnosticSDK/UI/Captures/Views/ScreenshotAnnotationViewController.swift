import AVFoundation
import PencilKit
import UIKit

final class ScreenshotAnnotationViewController: UIViewController {
    private static let margin: CGFloat = 12

    private let image: UIImage?
    private let onSave: (UIImage) -> Void
    private let onClose: () -> Void
    private let toolPicker = PKToolPicker()

    private lazy var imageView: UIImageView = {
        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        return imageView
    }()

    private lazy var canvasView: PKCanvasView = {
        let canvasView = PKCanvasView()
        canvasView.overrideUserInterfaceStyle = .light
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.isScrollEnabled = false
        canvasView.drawingPolicy = .anyInput
        canvasView.tool = PKInkingTool(.pen, color: .systemRed, width: 6)
        canvasView.delegate = self
        return canvasView
    }()

    private lazy var saveItem = UIBarButtonItem(barButtonSystemItem: .save, target: self, action: #selector(save))
    private lazy var undoItem = UIBarButtonItem(
        image: UIImage(systemName: "arrow.uturn.backward"),
        style: .plain,
        target: self,
        action: #selector(undoLastStroke)
    )

    init(imageURL: URL, onSave: @escaping (UIImage) -> Void, onClose: @escaping () -> Void) {
        self.image = UIImage(contentsOfFile: imageURL.path)
        self.onSave = onSave
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Annotate"
        view.backgroundColor = .systemGroupedBackground
        view.addSubview(imageView)
        view.addSubview(canvasView)
        undoItem.accessibilityLabel = "Undo"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItems = [saveItem, undoItem]
        refreshItems()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        toolPicker.overrideUserInterfaceStyle = .light
        toolPicker.colorUserInterfaceStyle = .light
        toolPicker.selectedTool = canvasView.tool
        toolPicker.addObserver(canvasView)
        toolPicker.addObserver(self)
        toolPicker.setVisible(true, forFirstResponder: canvasView)
        canvasView.becomeFirstResponder()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutImage()
    }

    private func layoutImage() {
        guard let image else { return }
        let obscuredFrame = toolPicker.frameObscured(in: view)
        var availableFrame = view.bounds.inset(by: view.safeAreaInsets)
        if !obscuredFrame.isEmpty {
            availableFrame.size.height = min(availableFrame.maxY, obscuredFrame.minY - Self.margin) - availableFrame.minY
        }
        let imageFrame = AVMakeRect(
            aspectRatio: image.size,
            insideRect: availableFrame.insetBy(dx: Self.margin, dy: Self.margin)
        )
        let previousWidth = canvasView.frame.width
        guard imageFrame != canvasView.frame, imageFrame.width > 0 else { return }
        imageView.frame = imageFrame
        canvasView.frame = imageFrame
        guard previousWidth > 0, !canvasView.drawing.strokes.isEmpty else { return }
        let scale = imageFrame.width / previousWidth
        canvasView.drawing.transform(using: CGAffineTransform(scaleX: scale, y: scale))
    }

    private func refreshItems() {
        let hasStrokes = !canvasView.drawing.strokes.isEmpty
        saveItem.isEnabled = hasStrokes
        undoItem.isEnabled = hasStrokes
    }

    private func makeAnnotatedImage(from image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        format.preferredRange = .standard
        let imageBounds = CGRect(origin: .zero, size: image.size)
        let drawingScale = image.size.width * image.scale / canvasView.bounds.width
        var drawingImage = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            drawingImage = canvasView.drawing.image(from: canvasView.bounds, scale: drawingScale)
        }
        return UIGraphicsImageRenderer(bounds: imageBounds, format: format).image { _ in
            image.draw(in: imageBounds)
            drawingImage.draw(in: imageBounds)
        }
    }

    @objc private func save() {
        guard let image else { return }
        onSave(makeAnnotatedImage(from: image))
        onClose()
    }

    @objc private func undoLastStroke() {
        canvasView.undoManager?.undo()
    }

    @objc private func cancel() {
        guard !canvasView.drawing.strokes.isEmpty else {
            onClose()
            return
        }
        let confirmation = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        confirmation.addAction(UIAlertAction(title: "Discard Annotations", style: .destructive) { [weak self] _ in
            self?.onClose()
        })
        confirmation.addAction(UIAlertAction(title: "Keep Editing", style: .cancel))
        confirmation.popoverPresentationController?.barButtonItem = navigationItem.leftBarButtonItem
        present(confirmation, animated: true)
    }
}

extension ScreenshotAnnotationViewController: PKCanvasViewDelegate, PKToolPickerObserver {

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        refreshItems()
    }

    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        layoutImage()
    }

    func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
        layoutImage()
    }
}
