import SwiftUI
import LLMKit

/// Always-visible model status: shows what "Bộ não AI" is doing right now (installed model name,
/// download progress, error, or "not installed") and opens the ModelManagerView on tap. Placed in
/// the sidebar bottom bar and as a labeled toolbar entry — the model is a visible object, never a
/// hidden modal (redesign principle 4; F-iPad-4 class impossible when the manager is always here).
struct ModelStatusChip: View {
    @Bindable var host: EngineHost
    /// Compact = toolbar variant (shorter text); full = sidebar bottom variant.
    var compact = false
    @State private var showManager = false

    var body: some View {
        Button { showManager = true } label: {
            HStack(spacing: 6) {
                statusIcon
                statusText.lineLimit(1)
                if case .downloading(_, let p) = host.state {
                    Text("\(Int(p * 100))%").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(compact ? .small : .regular)
        .sheet(isPresented: $showManager) {
            ModelManagerView(host: host)
        }
    }

    @ViewBuilder private var statusIcon: some View {
        switch host.state {
        case .ready:
            Image(systemName: "brain.head.profile").foregroundStyle(.green)
        case .downloading, .loading:
            ProgressView().controlSize(.small)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .idle:
            Image(systemName: "brain").foregroundStyle(.orange)
        }
    }

    private var statusText: Text {
        switch host.state {
        case .ready:
            let name = ModelCatalog.llms.first { $0.id == host.loadedModelID }?.displayName
            return Text(compact ? "Bộ não AI" : (name ?? "Bộ não AI"))
        case .downloading:
            return Text("Đang tải…")
        case .loading(let msg):
            return Text(compact ? "Đang nạp…" : msg)
        case .failed:
            return Text("Lỗi mô hình")
        case .idle:
            return Text("Chưa cài mô hình")
        }
    }
}
