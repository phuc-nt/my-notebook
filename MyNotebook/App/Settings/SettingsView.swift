import SwiftUI
import SwiftData
import NotebookCore

/// Settings: backup / restore (staged swap) / storage usage / wipe-all. Backup quiesces the
/// enrichment coordinator first so the copied store is consistent (checkpointWAL is a no-op stub).
struct SettingsView: View {
    let store: NotebookStore
    var coordinator: EnrichmentCoordinator?
    @Environment(\.modelContext) private var context
    @State private var message: String?
    @State private var showRestoreImporter = false
    @State private var showWipeConfirm = false
    @State private var showRelaunchNotice = false
    @State private var busy = false
    @AppStorage("useWebMathRenderer") private var useWebMathRenderer = true

    var body: some View {
        Form {
            Section("Sao lưu & khôi phục") {
                Button {
                    Task { await backup() }
                } label: { Label("Sao lưu dữ liệu…", systemImage: "arrow.up.doc") }
                    .disabled(busy)
                Button {
                    showRestoreImporter = true
                } label: { Label("Khôi phục từ bản sao lưu…", systemImage: "arrow.down.doc") }
                    .disabled(busy)
                Text("Khôi phục sẽ áp dụng khi khởi động lại ứng dụng; dữ liệu hiện tại được giữ an toàn.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Hiển thị") {
                Toggle("Hiển thị công thức toán & bảng", isOn: $useWebMathRenderer)
                Text("Dùng bộ hiển thị ngoại tuyến cho công thức LaTeX và bảng. Tắt để dùng bản chữ đơn giản.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Dung lượng") {
                LabeledContent("Kho dữ liệu", value: storeSizeText)
                LabeledContent("Mô hình", value: modelsSizeText)
            }

            Section {
                Button(role: .destructive) { showWipeConfirm = true } label: {
                    Label("Xoá toàn bộ dữ liệu", systemImage: "trash")
                }
            }

            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 360)
        .fileImporter(isPresented: $showRestoreImporter, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { Task { await restore(from: url) } }
        }
        .confirmationDialog("Xoá toàn bộ dữ liệu? Không thể hoàn tác.", isPresented: $showWipeConfirm) {
            Button("Xoá tất cả", role: .destructive) { wipeAll() }
            Button("Huỷ", role: .cancel) {}
        }
        .alert("Cần khởi động lại", isPresented: $showRelaunchNotice) {
            Button("Đóng") {}
        } message: { Text("Bản khôi phục sẽ được áp dụng khi bạn mở lại ứng dụng.") }
    }

    // MARK: - Actions

    private func backup() async {
        busy = true; defer { busy = false }
        await coordinator?.cancelAll()   // quiesce writers for a consistent snapshot
        let panel = pickDirectory(title: "Chọn nơi lưu bản sao lưu")
        guard let dest = panel else { return }
        do { try store.exportStore(to: dest); message = "Đã sao lưu." }
        catch { message = "Sao lưu lỗi: \(error.localizedDescription)" }
    }

    private func restore(from backupDir: URL) async {
        busy = true; defer { busy = false }
        let needsAccess = backupDir.startAccessingSecurityScopedResource()
        defer { if needsAccess { backupDir.stopAccessingSecurityScopedResource() } }
        do {
            try store.stageRestore(fromBackupDir: backupDir)
            showRelaunchNotice = true
        } catch { message = "Khôi phục lỗi: \(error.localizedDescription)" }
    }

    private func wipeAll() {
        do {
            for nb in try context.fetch(FetchDescriptor<Notebook>()) { context.delete(nb) }
            try context.save()
            message = "Đã xoá toàn bộ dữ liệu."
        } catch { message = "Xoá lỗi: \(error.localizedDescription)" }
    }

    // MARK: - Helpers

    private var storeSizeText: String { dirSize(store.storeDirectory) }
    private var modelsSizeText: String {
        dirSize(store.storeDirectory.appendingPathComponent("Models"))
    }
    private func dirSize(_ url: URL) -> String {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return "0 MB" }
        var total = 0
        for case let f as URL in e { total += (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }
        return String(format: "%.0f MB", Double(total) / 1_000_000)
    }
    private func pickDirectory(title: String) -> URL? {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.title = title
        return panel.runModal() == .OK ? panel.url : nil
        #else
        return nil
        #endif
    }
}

import UniformTypeIdentifiers
