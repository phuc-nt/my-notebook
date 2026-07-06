import SwiftUI
import LLMKit

/// Onboarding / model setup: one primary action (install the recommended "Bộ não AI"), a hidden
/// list of other catalog models, and the current load state. Zero jargon by default.
struct ModelSetupView: View {
    @Bindable var host: EngineHost
    var onReady: () -> Void = {}
    @State private var showAllModels = false

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "brain.head.profile").font(.system(size: 56)).foregroundStyle(Color.accentColor)
            Text("Bộ não AI trên máy của bạn").font(.title.bold())
            Text("Dữ liệu không rời khỏi máy. Chỉ khi tải mô hình hoặc thêm liên kết web mới cần Internet.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)

            switch host.state {
            case .loading(let msg):
                ProgressView(msg)
            case .downloading(let msg, let p):
                VStack(spacing: 6) {
                    ProgressView(value: p) { Text(msg) }
                    Text("\(Int(p * 100))%").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: 300)
            case .ready:
                VStack(spacing: 4) {
                    Label("Đã sẵn sàng", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if let id = host.loadedModelID,
                       let entry = ModelCatalog.llms.first(where: { $0.id == id }) {
                        Text("Đang dùng: \(entry.displayName)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Button("Bắt đầu") { onReady() }.buttonStyle(.borderedProminent)
            case .failed(let msg):
                Label(msg, systemImage: "exclamationmark.triangle").foregroundStyle(.red).multilineTextAlignment(.center)
                retryButton
            case .idle:
                retryButton
            }

            // Model switching must stay available AFTER first install (device finding F-iPad-4:
            // the old `if !host.isReady` gate hid this list forever once a model loaded, leaving
            // no way to change or install another model). EngineHost.load handles the safe swap
            // (beforeReload drains enrichment; interactive turns bracket the engine).
            if case .downloading = host.state {
                // hide the list while a download is in flight (one at a time)
            } else if case .loading = host.state {
                // likewise while loading
            } else {
                Button(showAllModels ? "Ẩn lựa chọn khác" : "Chọn mô hình khác") { showAllModels.toggle() }
                    .font(.caption)
                if showAllModels {
                    ForEach(ModelCatalog.llms) { m in
                        Button {
                            showAllModels = false
                            Task { await host.load(m) }
                        } label: {
                            HStack {
                                if m.id == host.loadedModelID {
                                    Image(systemName: "checkmark").foregroundStyle(.green)
                                }
                                VStack(alignment: .leading) { Text(m.displayName); Text("Cần máy \(m.minRAMGB)GB").font(.caption2).foregroundStyle(.secondary) }
                                Spacer(); Text(String(format: "%.1fGB", m.sizeGB)).font(.caption)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(m.id == host.loadedModelID)
                    }
                }
            }
        }
        .padding(32).frame(maxWidth: 460)
        .onChange(of: host.isReady) { if host.isReady { onReady() } }
    }

    private var retryButton: some View {
        Button {
            Task { await host.load(host.recommendedModel) }
        } label: {
            Label("Cài \(host.recommendedModel.displayName)", systemImage: "arrow.down.circle.fill")
        }.buttonStyle(.borderedProminent)
    }
}
