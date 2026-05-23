import Foundation

/// Lightweight performance profiler for timing operations and reporting results
class PerformanceProfiler {
    private var timings: [String: TimeInterval] = [:]
    private var startTimes: [String: Date] = [:]
    private let logger: Logger
    private let lock = NSLock()
    
    init(logger: Logger) {
        self.logger = logger
    }
    
    // MARK: - Manual Timing
    
    /// Start timing a named operation
    func startTiming(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        startTimes[name] = Date()
    }
    
    /// Stop timing a named operation and record elapsed time
    func stopTiming(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        
        guard let start = startTimes[name] else { return }
        let elapsed = Date().timeIntervalSince(start)
        timings[name] = elapsed
        startTimes.removeValue(forKey: name)
    }
    
    // MARK: - Convenience Wrapper
    
    /// Measure the execution time of a throwing block
    @discardableResult
    func measure<T>(_ name: String, block: () throws -> T) rethrows -> T {
        startTiming(name)
        defer { stopTiming(name) }
        return try block()
    }
    
    // MARK: - Reporting
    
    /// Print a formatted performance report
    func printReport() {
        lock.lock()
        let sortedTimings = timings.sorted { $0.value > $1.value }
        lock.unlock()
        
        guard !sortedTimings.isEmpty else { return }
        
        print("\n📊 PERFORMANCE REPORT")
        print(String(repeating: "─", count: 50))
        
        for (name, duration) in sortedTimings {
            let formatted = formatDuration(duration)
            print("  \(name): \(formatted)")
        }
        
        print(String(repeating: "─", count: 50))
        
        if let total = timings["Total Execution"] {
            print("  Total: \(formatDuration(total))")
        }
    }
    
    /// Get timing for a specific operation (for programmatic access)
    func timing(for name: String) -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return timings[name]
    }
    
    // MARK: - Formatting
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        if duration < 0.001 {
            return String(format: "%.2f µs", duration * 1_000_000)
        } else if duration < 1.0 {
            return String(format: "%.1f ms", duration * 1000)
        } else {
            return String(format: "%.2f s", duration)
        }
    }
}
