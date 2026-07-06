import SwiftUI
import SwiftData
import NotebookCore

/// App entry point. One SwiftUI codebase for macOS + iOS (iPhone/iPad). Injects the local-only
/// SwiftData store (CloudKit off) into the environment.
@main
struct MyNotebookApp: App {
    private let store: NotebookStore?
    private let startupError: String?

    init() {
        // On-disk store has its own backup-then-retry recovery. If even that fails, try an
        // in-memory store so the app is usable this session. If BOTH fail (e.g. a schema/
        // migration bug that also breaks in-memory), render an error scene rather than trapping.
        if let s = try? NotebookStore() {
            store = s; startupError = nil
        } else if let mem = try? NotebookStore(inMemory: true) {
            store = mem
            startupError = "Không mở được kho dữ liệu trên đĩa; đang dùng bộ nhớ tạm cho phiên này."
        } else {
            store = nil
            startupError = "Không khởi tạo được kho dữ liệu. Vui lòng khởi động lại hoặc cài lại ứng dụng."
        }
    }

    @State private var engineHost = EngineHost()

    var body: some Scene {
        WindowGroup {
            if let store {
                AppRootView(startupWarning: startupError, engineHost: engineHost)
                    .modelContainer(store.container)
            } else {
                ContentUnavailableView(
                    "Lỗi khởi tạo",
                    systemImage: "exclamationmark.triangle",
                    description: Text(startupError ?? "Lỗi không xác định.")
                )
            }
        }
    }
}
