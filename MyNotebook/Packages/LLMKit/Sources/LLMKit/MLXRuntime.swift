import Foundation
import MLX

/// Runtime memory controls for MLX on constrained devices (iPhone/iPad). MLX keeps a GPU buffer
/// cache that is NOT freed when Swift model references drop — on an 8GB iPad, loading a second
/// model while the previous model's cache is still resident pushes past the per-app memory limit
/// and the OS jetsams (kills) the app. Call `releaseGPUCache()` right after dropping a model.
public enum MLXRuntime {
    /// Return MLX's cached GPU buffers to the OS (call after releasing a model, before loading the
    /// next). Also snaps the peak counter so the next load measures from a clean baseline.
    public static func releaseGPUCache() {
        MLX.GPU.clearCache()
    }

    /// Cap the MLX GPU buffer cache so it doesn't grow unbounded on RAM-limited devices. Set once
    /// at launch. `mb` megabytes.
    public static func setCacheLimit(mb: Int) {
        MLX.GPU.set(cacheLimit: mb * 1024 * 1024)
    }

    /// Current MLX-allocated memory (active + cache), bytes — for diagnostics.
    public static var allocatedBytes: Int { MLX.GPU.activeMemory + MLX.GPU.cacheMemory }

    /// After a model is released, wait (bounded) for MLX's memory to actually drop before loading
    /// the next one. On RAM-limited iOS a single `clearCache()` + fixed sleep is a guess: the old
    /// `MLXTextEngine` actor / `ModelContainer` is freed by ARC asynchronously and an in-flight
    /// stream can still retain it, so its Metal buffers may still be resident when the next 4B
    /// model loads → two models co-resident → jetsam. This polls `activeMemory` (live weights, NOT
    /// the reclaimable cache) until it settles below `settleBytes` or `timeout` elapses, clearing
    /// the cache each iteration. Returns the final active byte count so the caller can log/decide.
    public static func drainAfterRelease(settleBytes: Int, timeout: TimeInterval = 6,
                                         poll: TimeInterval = 0.15) async -> Int {
        var elapsed: TimeInterval = 0
        MLX.GPU.clearCache()
        while MLX.GPU.activeMemory > settleBytes && elapsed < timeout {
            try? await Task.sleep(for: .seconds(poll))
            elapsed += poll
            MLX.GPU.clearCache()
        }
        return MLX.GPU.activeMemory
    }
}
