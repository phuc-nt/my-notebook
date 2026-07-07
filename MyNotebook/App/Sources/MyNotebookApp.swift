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
        // Apply any staged restore BEFORE opening the store (swap happens while nothing holds the
        // SQLite file — red-team fix; never copy over an open store).
        NotebookStore.applyPendingRestore()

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

    var body: some Scene {
        WindowGroup {
            if let store {
                RootContainerView(store: store, startupError: startupError)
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

/// Owns the app-session engine host + enrichment coordinator (both need the live store/container).
struct RootContainerView: View {
    let store: NotebookStore
    let startupError: String?
    @State private var engineHost = EngineHost()
    @State private var coordinator: EnrichmentCoordinator?

    var body: some View {
        AppRootView(startupWarning: startupError, engineHost: engineHost, coordinator: coordinator, store: store)
            .task {
                if coordinator == nil {
                    let coord = EnrichmentCoordinator(container: store.container, host: engineHost)
                    engineHost.beforeReload = { await coord.cancelAll() }
                    coordinator = coord
                }
                // Auto-load the last model if it's already downloaded, so returning users don't see
                // "Cần cài mô hình AI" every launch. No-op (stays idle) if nothing is cached.
                await engineHost.autoloadLastModelIfCached()
            }
    }
}
