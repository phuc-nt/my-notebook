import SwiftUI
import NotebookCore

/// Modal-sheet wrapper around `AddSourceContent`: adds the title, sheet frame, and dismiss on
/// finish/cancel. Kept as the existing public entry point for `SourceListView` (unchanged API).
struct AddSourceSheet: View {
    let notebook: Notebook
    var onAdded: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Thêm nguồn").font(.title2.bold())
            AddSourceContent(
                notebook: notebook,
                onFinish: { onAdded(); dismiss() },
                onCancel: { dismiss() }
            )
        }
        .padding(24).frame(width: 460)
    }
}
