#if DEBUG
import SwiftUI

/// DEBUG-only floating RAM readout for the Track B device spike. Shows current + peak
/// phys_footprint so an on-device run can record peak RAM per model/turn. Compiled out of Release.
struct MemoryOverlay: View {
    @StateObject private var mem = MemoryFootprintLogger.shared

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(String(format: "RAM %.0f MB", mem.currentMB)).bold()
            Text(String(format: "peak %.0f MB", mem.peakMB)).foregroundStyle(.orange)
        }
        .font(.system(size: 10, weight: .medium, design: .monospaced))
        .padding(4)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 5))
        .foregroundStyle(.white)
        .padding(6)
        .onTapGesture { mem.resetPeak() }   // tap to reset peak before a measured op
        .task { mem.start() }
        .allowsHitTesting(true)
    }
}
#endif
