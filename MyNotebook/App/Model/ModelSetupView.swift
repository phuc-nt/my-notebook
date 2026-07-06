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
                Label("Đã sẵn sàng", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Button("Bắt đầu") { onReady() }.buttonStyle(.borderedProminent)
            case .failed(let msg):
                Label(msg, systemImage: "exclamationmark.triangle").foregroundStyle(.red).multilineTextAlignment(.center)
                retryButton
            case .idle:
                retryButton
            }

            if !host.isReady {
                Button(showAllModels ? "Ẩn lựa chọn khác" : "Chọn mô hình khác") { showAllModels.toggle() }
                    .font(.caption)
                if showAllModels {
                    ForEach(ModelCatalog.llms) { m in
                        Button {
                            Task { await host.load(m) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) { Text(m.displayName); Text("Cần máy \(m.minRAMGB)GB").font(.caption2).foregroundStyle(.secondary) }
                                Spacer(); Text(String(format: "%.1fGB", m.sizeGB)).font(.caption)
                            }
                        }.buttonStyle(.bordered)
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
