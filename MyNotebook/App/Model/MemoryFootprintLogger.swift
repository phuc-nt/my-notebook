#if DEBUG
import Foundation
import os

/// DEBUG-only peak-RAM sampler for the Track B iOS device spike. Samples the process
/// `phys_footprint` (the number iOS jetsam actually watches) on a timer and tracks the max, so an
/// on-device run can read peak RAM per model without Instruments. Fully compiled out of Release
/// (the whole file is `#if DEBUG`) — it can never ship to a gov user's build.
@MainActor
public final class MemoryFootprintLogger: ObservableObject {
    public static let shared = MemoryFootprintLogger()

    @Published public private(set) var currentMB: Double = 0
    @Published public private(set) var peakMB: Double = 0

    private var timer: Timer?

    public func start(interval: TimeInterval = 0.5) {
        stop()
        peakMB = 0
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.sample() }
        }
        sample()
    }

    public func stop() { timer?.invalidate(); timer = nil }

    /// Reset the peak (call right before a measured operation, e.g. model load or a chat turn).
    public func resetPeak() { peakMB = currentMB }

    private func sample() {
        guard let mb = Self.physFootprintMB() else { return }
        currentMB = mb
        peakMB = max(peakMB, mb)
    }

    /// Current resident+compressed footprint in MB via `task_vm_info.phys_footprint`.
    static func physFootprintMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576.0
    }
}
#endif
