import SwiftUI
import SwiftData
import NotebookCore

/// App entry point. One SwiftUI codebase for macOS + iOS (iPhone/iPad). Injects the local-only
/// SwiftData store (CloudKit off) into the environment.
@main
struct MyNotebookApp: App {
    private let store: NotebookStore

    init() {
        // If the store fails to open even after recovery, fall back to an in-memory store so the
        // app still launches; the error is surfaced by the UI layer.
        if let s = try? NotebookStore() {
            self.store = s
        } else {
            // Last-resort in-memory store (should be unreachable given recovery path).
            self.store = try! NotebookStore(inMemory: true)
        }
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .modelContainer(store.container)
        }
    }
}
