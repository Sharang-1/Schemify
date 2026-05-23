import XCTest
@testable import Schemify

final class TwoTierFileCacheTests: XCTestCase {
    
    // MARK: - Basic Retrieval
    
    func testGetContent_ReadFromDisk() throws {
        let cache = TwoTierFileCache()
        cache.beginExtraction()
        
        // Create a temp file
        let tempFile = NSTemporaryDirectory() + "cache_test_\(UUID().uuidString).swift"
        try "let x = 42".write(toFile: tempFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tempFile) }
        
        let content = try cache.getContent(at: tempFile)
        XCTAssertEqual(content, "let x = 42")
    }
    
    func testGetContent_MissOnFirstAccess() throws {
        let cache = TwoTierFileCache()
        cache.beginExtraction()
        
        let tempFile = NSTemporaryDirectory() + "cache_test_\(UUID().uuidString).swift"
        try "hello".write(toFile: tempFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tempFile) }
        
        _ = try cache.getContent(at: tempFile)
        
        // Should have 1 miss, 0 hits
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("Misses: 1"))
    }
    
    // MARK: - PRIMARY Cache (Discovery)
    
    func testPrimaryCacheHit_AfterDiscovery() throws {
        let cache = TwoTierFileCache()
        cache.beginDiscovery()
        
        let path = "/fake/path/Model.swift"
        cache.handleDiscovery(filePath: path, content: "struct Model {}", hasMacro: true)
        
        cache.beginExtraction()
        
        let content = try cache.getContent(at: path)
        XCTAssertEqual(content, "struct Model {}")
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("PRIMARY hits: 1"))
    }
    
    func testPrimaryCache_IgnoresNonMacroFiles() throws {
        let cache = TwoTierFileCache()
        cache.beginDiscovery()
        
        cache.handleDiscovery(filePath: "/fake/Util.swift", content: "func util() {}", hasMacro: false)
        
        cache.beginExtraction()
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("PRIMARY: 0/"))
    }
    
    func testPrimaryCache_RespectsMaxSize() {
        let cache = TwoTierFileCache(maxPrimarySize: 2, maxSecondarySize: 10)
        cache.beginDiscovery()
        
        cache.handleDiscovery(filePath: "/a.swift", content: "a", hasMacro: true)
        cache.handleDiscovery(filePath: "/b.swift", content: "b", hasMacro: true)
        cache.handleDiscovery(filePath: "/c.swift", content: "c", hasMacro: true) // Should not be cached
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("PRIMARY: 2/2"))
    }
    
    // MARK: - SECONDARY Cache (LRU)
    
    func testSecondaryCacheHit_OnRepeatedAccess() throws {
        let cache = TwoTierFileCache()
        cache.beginExtraction()
        
        let tempFile = NSTemporaryDirectory() + "cache_lru_\(UUID().uuidString).swift"
        try "content".write(toFile: tempFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tempFile) }
        
        // First access = miss
        _ = try cache.getContent(at: tempFile)
        // Second access = SECONDARY hit
        _ = try cache.getContent(at: tempFile)
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("SECONDARY hits: 1"))
        XCTAssertTrue(stats.contains("Misses: 1"))
    }
    
    func testSecondaryLRUEviction() throws {
        let cache = TwoTierFileCache(maxPrimarySize: 300, maxSecondarySize: 2)
        cache.beginExtraction()
        
        // Create 3 temp files
        var tempFiles: [String] = []
        for i in 0..<3 {
            let path = NSTemporaryDirectory() + "lru_\(i)_\(UUID().uuidString).swift"
            try "file\(i)".write(toFile: path, atomically: true, encoding: .utf8)
            tempFiles.append(path)
        }
        defer { tempFiles.forEach { try? FileManager.default.removeItem(atPath: $0) } }
        
        // Access all 3 → fills SECONDARY (capacity 2), evicts first
        _ = try cache.getContent(at: tempFiles[0])
        _ = try cache.getContent(at: tempFiles[1])
        _ = try cache.getContent(at: tempFiles[2])
        
        // Access file[0] again → should be a miss (was evicted)
        _ = try cache.getContent(at: tempFiles[0])
        
        // 4 misses total (3 first accesses + 1 eviction re-read)
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("Misses: 4"))
    }
    
    // MARK: - Early Release
    
    func testEarlyRelease_RemovesFromPrimary() throws {
        let cache = TwoTierFileCache()
        cache.beginDiscovery()
        
        let path = "/fake/Model.swift"
        cache.handleDiscovery(filePath: path, content: "struct Model {}", hasMacro: true)
        
        cache.beginExtraction()
        
        // Verify it's in PRIMARY
        let content1 = try cache.getContent(at: path)
        XCTAssertEqual(content1, "struct Model {}")
        
        // Begin + end processing triggers early release
        cache.beginProcessing(filePath: path)
        cache.endProcessing(filePath: path)
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("Early releases: 1"))
    }
    
    // MARK: - Phase Management
    
    func testDiscoveryPhase_DoesNotCacheInSecondary() throws {
        let cache = TwoTierFileCache()
        cache.beginDiscovery()
        
        let tempFile = NSTemporaryDirectory() + "disc_\(UUID().uuidString).swift"
        try "data".write(toFile: tempFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tempFile) }
        
        _ = try cache.getContent(at: tempFile)
        // Access again — still a miss because SECONDARY doesn't cache during discovery
        _ = try cache.getContent(at: tempFile)
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("SECONDARY hits: 0"))
    }
}
