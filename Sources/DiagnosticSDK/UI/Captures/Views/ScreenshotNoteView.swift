import SwiftUI

struct ScreenshotNoteView: View {
    private static let thumbnailWidth: CGFloat = 96

    let screenshot: CapturedScreenshot
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isNoteFocused: Bool
    @State private var note: String

    init(screenshot: CapturedScreenshot, onSave: @escaping (String) -> Void) {
        self.screenshot = screenshot
        self.onSave = onSave
        _note = State(initialValue: screenshot.note ?? "")
    }

    var body: some View {
        NavigationView {
            HStack(alignment: .top, spacing: 12) {
                ScreenshotGridCell(
                    screenshot: screenshot.keepingDetails(of: nil),
                    isSelecting: false,
                    isSelected: false
                )
                .frame(width: Self.thumbnailWidth)
                noteEditor
            }
            .padding(16)
            .navigationBarTitle(verbatim: screenshot.title, displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(verbatim: "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Save") {
                        onSave(note)
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { isNoteFocused = true }
    }

    private var noteEditor: some View {
        TextEditor(text: $note)
            .focused($isNoteFocused)
            .accessibilityLabel(verbatim: "Note")
            .overlay(alignment: .topLeading) {
                if note.isEmpty {
                    Text(verbatim: "What is wrong on this screen?")
                        .foregroundColor(.secondary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}
