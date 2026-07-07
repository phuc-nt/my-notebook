import SwiftUI
import LLMKit

/// Manage the on-device "Bộ não AI": see what's installed/running, install or switch models at
/// ANY time (F-iPad-4 fix, by construction), with download progress, RAM guidance, and errors
/// surfaced inline. Switching is disabled while a chat turn streams (red team CRITICAL: nothing
/// drains an in-flight chat turn inside EngineHost.load, so a mid-stream swap would keep old+new
/// weights co-resident and defeat the RAM guard → jetsam on 8GB devices).
///
/// No delete-download this round: model files live in the shared hub cache; cache management is
/// a future phase.
struct ModelManagerView: View {
    @Bindable var host: EngineHost
    /// Onboarding embeds this view and advances when a model becomes ready.
    var onReady: (() -> Void)? = nil
    /// Embedded mode (onboarding step): no NavigationStack chrome, no Đóng button.
    var embedded = false
    @Environment(\.dismiss) private var dismiss

    private var busy: Bool {
        if case .downloading = host.state { return true }
        if case .loading = host.state { return true }
        return false
    }
    private var chatStreaming: Bool { host.interactiveTurns > 0 }

    var body: some View {
        Group {
            if embedded {
                managerList
            } else {
                NavigationStack {
                    managerList
                        .navigationTitle("Bộ não AI")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                        }
                }
                #if os(macOS)
                .frame(minWidth: 440, minHeight: 420)
                #endif
            }
        }
        .onChange(of: host.isReady) { if host.isReady { onReady?() } }
    }

    private var managerList: some View {
        List {
            Section {
                LabeledContent("RAM máy nhận diện", value: "\(host.capabilities.physicalRAMGB)GB")
                    .font(.caption)
                #if DEBUG
                let e = ModelCatalog.llms.first { $0.id == host.loadedModelID } ?? ModelCatalog.llms[0]
                LabeledContent("Cache \(e.hfRepo)", value: MLXTextEngine.isCached(e) ? "CÓ" : "KHÔNG")
                    .font(.caption2).foregroundStyle(.secondary)
                #endif
            }
            currentSection
            catalogSection
            Section {
                Text("Dữ liệu không rời khỏi máy. Chỉ khi tải mô hình hoặc thêm liên kết web mới cần Internet.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder private var currentSection: some View {
        Section("Hiện tại") {
            switch host.state {
            case .ready:
                if let entry = ModelCatalog.llms.first(where: { $0.id == host.loadedModelID }) {
                    HStack {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        VStack(alignment: .leading) {
                            Text(entry.displayName)
                            Text(String(format: "%.1fGB · cần máy %dGB", entry.sizeGB, entry.minRAMGB))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Label("Đã sẵn sàng", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
            case .downloading(let msg, let p):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: p) { Text(msg).font(.caption) }
                    Text("\(Int(p * 100))%").font(.caption2).foregroundStyle(.secondary)
                }
            case .loading(let msg):
                HStack { ProgressView().controlSize(.small); Text(msg).font(.caption) }
            case .failed(let msg):
                VStack(alignment: .leading, spacing: 6) {
                    Label(msg, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    Button("Thử lại") { Task { await host.load(host.recommendedModel) } }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                }
            case .idle:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Chưa cài mô hình nào.")
                    Button {
                        Task { await host.load(host.recommendedModel) }
                    } label: {
                        Label("Cài \(host.recommendedModel.displayName)", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            if chatStreaming {
                Label("Đang trả lời — chờ xong để đổi mô hình.", systemImage: "hourglass")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var catalogSection: some View {
        Section("Có thể cài") {
            ForEach(ModelCatalog.llms) { m in
                catalogRow(m)
            }
        }
    }

    @ViewBuilder private func catalogRow(_ m: ModelEntry) -> some View {
        let isCurrent = m.id == host.loadedModelID && host.isReady
        let admitted = host.lifecycleAdmits(m)
        HStack {
            VStack(alignment: .leading) {
                Text(m.displayName)
                Text(admitted
                     ? String(format: "%.1fGB · cần máy %dGB", m.sizeGB, m.minRAMGB)
                     : "Máy không đủ RAM (cần \(m.minRAMGB)GB)")
                    .font(.caption)
                    .foregroundStyle(admitted ? Color.secondary : Color.orange)
            }
            Spacer()
            if isCurrent {
                Label("Đang dùng", systemImage: "checkmark").font(.caption).foregroundStyle(.green)
            } else {
                Button(host.loadedModelID == nil ? "Cài" : "Đổi sang") {
                    Task { await host.load(m) }
                }
                .buttonStyle(.bordered).controlSize(.small)
                .disabled(!admitted || busy || chatStreaming)
            }
        }
    }
}
