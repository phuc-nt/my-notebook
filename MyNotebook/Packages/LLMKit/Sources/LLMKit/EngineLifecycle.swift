import Foundation

/// Detects device capabilities to pick a default model and enforce the RAM guard.
public struct DeviceCapabilities: Sendable {
    public let physicalRAMGB: Int
    public let isAppleSilicon: Bool

    public init(physicalRAMGB: Int, isAppleSilicon: Bool) {
        self.physicalRAMGB = physicalRAMGB
        self.isAppleSilicon = isAppleSilicon
    }

    /// Read from the host. RAM rounds to the NEAREST whole GB — `physicalMemory` on iOS reports
    /// slightly under the marketed size (an 8GB iPad returns ~7.7GB), so flooring wrongly demoted
    /// an 8GB device to "7GB" and blocked models that fit. Nearest-rounding restores the true tier.
    public static func current() -> DeviceCapabilities {
        let bytes = ProcessInfo.processInfo.physicalMemory
        let gb = Int((Double(bytes) / (1024 * 1024 * 1024)).rounded())
        #if arch(arm64)
        let silicon = true
        #else
        let silicon = false
        #endif
        return DeviceCapabilities(physicalRAMGB: gb, isAppleSilicon: silicon)
    }
}

/// Decides whether a given model (or a chat+embedder pair) can be admitted on this device.
/// Red-team fix: the RAM guard budgets the SUM of the resident chat model AND embedder, and
/// "one CHAT model at a time" — the embedder is exempt from the chat single-slot rule but counts
/// toward the combined budget. MLX requires Apple Silicon.
public struct EngineLifecycle: Sendable {
    public let capabilities: DeviceCapabilities
    /// Fraction of physical RAM we allow model weights (+ KV cache headroom) to occupy.
    public let ramBudgetFraction: Double

    public init(capabilities: DeviceCapabilities = .current(), ramBudgetFraction: Double = 0.6) {
        self.capabilities = capabilities
        self.ramBudgetFraction = ramBudgetFraction
    }

    public enum Admission: Sendable, Equatable {
        case admit
        case rejectNotAppleSilicon
        case rejectInsufficientRAM(neededGB: Double, budgetGB: Double)
    }

    private var budgetGB: Double { Double(capabilities.physicalRAMGB) * ramBudgetFraction }

    /// Can this single model be loaded, considering an already-resident companion (e.g. the
    /// embedder when loading the chat model, or vice versa)?
    public func admit(_ entry: ModelEntry, alongside resident: ModelEntry? = nil) -> Admission {
        guard capabilities.isAppleSilicon else { return .rejectNotAppleSilicon }
        let needed = entry.sizeGB + (resident?.sizeGB ?? 0)
        // Require the entry's declared minimum RAM (accounts for KV cache + runtime, not just
        // on-disk weights), with a 1GB tolerance: `physicalMemory` under-reports (an 8GB device
        // reads ~7.7GB), so an exact `minRAMGB <= detectedRAM` wrongly rejects a model that fits.
        let minOK = entry.minRAMGB <= capabilities.physicalRAMGB + 1
        if needed <= budgetGB && minOK {
            return .admit
        }
        return .rejectInsufficientRAM(neededGB: needed, budgetGB: budgetGB)
    }

    /// The default LLM for this device (largest the RAM tier supports).
    public func defaultLLM() -> ModelEntry {
        ModelCatalog.defaultLLM(forRAMGB: capabilities.physicalRAMGB)
    }
}
