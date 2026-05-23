import XCTest
@testable import Schemify

final class PerformanceProfilerTests: XCTestCase {
    
    private func makeLogger() -> Logger {
        return Logger(verbose: false)
    }
    
    // MARK: - Timing
    
    func testMeasure_RecordsTiming() {
        let profiler = PerformanceProfiler(logger: makeLogger())
        
        profiler.measure("Test Op") {
            // Small delay
            Thread.sleep(forTimeInterval: 0.01)
        }
        
        let timing = profiler.timing(for: "Test Op")
        XCTAssertNotNil(timing)
        XCTAssertGreaterThan(timing!, 0.005)
    }
    
    func testStartStop_RecordsTiming() {
        let profiler = PerformanceProfiler(logger: makeLogger())
        
        profiler.startTiming("Manual")
        Thread.sleep(forTimeInterval: 0.01)
        profiler.stopTiming("Manual")
        
        let timing = profiler.timing(for: "Manual")
        XCTAssertNotNil(timing)
        XCTAssertGreaterThan(timing!, 0.005)
    }
    
    func testMeasure_ReturnsValue() {
        let profiler = PerformanceProfiler(logger: makeLogger())
        
        let result = profiler.measure("Compute") {
            return 42
        }
        
        XCTAssertEqual(result, 42)
    }
    
    func testMeasure_ThrowingBlock() throws {
        let profiler = PerformanceProfiler(logger: makeLogger())
        
        enum TestError: Error { case expected }
        
        XCTAssertThrowsError(try profiler.measure("Failing") {
            throw TestError.expected
        })
        
        // Timing should still be recorded (via defer)
        let timing = profiler.timing(for: "Failing")
        XCTAssertNotNil(timing)
    }
    
    func testTiming_NonExistentKey_ReturnsNil() {
        let profiler = PerformanceProfiler(logger: makeLogger())
        XCTAssertNil(profiler.timing(for: "DoesNotExist"))
    }
    
    func testStopTiming_WithoutStart_NoOp() {
        let profiler = PerformanceProfiler(logger: makeLogger())
        
        // Should not crash
        profiler.stopTiming("NeverStarted")
        XCTAssertNil(profiler.timing(for: "NeverStarted"))
    }
}
