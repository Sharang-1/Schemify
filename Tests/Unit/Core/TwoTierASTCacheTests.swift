import XCTest
import SwiftSyntax
import SwiftParser
@testable import Schemify

final class TwoTierASTCacheTests: XCTestCase {
    
    private func makeLogger() -> Logger {
        return Logger(verbose: false)
    }
    
    // MARK: - Basic Parsing
    
    func testGetOrParse_ReturnsValidAST() {
        let cache = TwoTierASTCache(logger: makeLogger())
        cache.beginExtraction()
        
        let code = "struct Foo { let x: Int }"
        let ast = cache.getOrParse(code, filePath: "/test/Foo.swift")
        
        // AST should be non-empty
        XCTAssertFalse(ast.statements.isEmpty || ast.description.isEmpty)
    }
    
    func testGetOrParse_NilFilePath_NoCaching() {
        let cache = TwoTierASTCache(logger: makeLogger())
        cache.beginExtraction()
        
        let code = "let x = 1"
        _ = cache.getOrParse(code, filePath: nil)
        _ = cache.getOrParse(code, filePath: nil)
        
        // No caching without filePath — both are misses
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("Misses: 0")) // nil path doesn't count
    }
    
    // MARK: - PRIMARY Cache (Macro Files)
    
    func testPrimaryHit_ForMacroFile() {
        let cache = TwoTierASTCache(logger: makeLogger())
        cache.beginExtraction()
        
        let path = "/test/Model.swift"
        cache.registerMacroFile(path)
        cache.beginProcessing(filePath: path)
        
        let code = "struct Model { let name: String }"
        _ = cache.getOrParse(code, filePath: path) // miss + cache in PRIMARY
        _ = cache.getOrParse(code, filePath: path) // PRIMARY hit
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("PRIMARY hits: 1"))
        XCTAssertTrue(stats.contains("Misses: 1"))
    }
    
    // MARK: - SECONDARY Cache (Inheritance Files)
    
    func testSecondaryHit_ForNonMacroFile() {
        let cache = TwoTierASTCache(logger: makeLogger())
        cache.beginExtraction()
        
        let path = "/test/BaseModel.swift"
        let code = "class BaseModel { var id: String }"
        
        _ = cache.getOrParse(code, filePath: path) // miss + cache in SECONDARY
        _ = cache.getOrParse(code, filePath: path) // SECONDARY hit
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("SECONDARY hits: 1"))
        XCTAssertTrue(stats.contains("Misses: 1"))
    }
    
    func testSecondaryEviction_PriorityBased() {
        let cache = TwoTierASTCache(maxSecondarySize: 2, logger: makeLogger())
        cache.beginExtraction()
        
        // Set up static priorities: BaseModel has highest priority
        cache.initializeStaticPriorities([
            "/test/BaseModel.swift": 100,
            "/test/Rare.swift": 1,
            "/test/Other.swift": 5
        ])
        
        let code1 = "class BaseModel {}"
        let code2 = "class Rare {}"
        let code3 = "class Other {}"
        
        // Fill SECONDARY
        _ = cache.getOrParse(code1, filePath: "/test/BaseModel.swift")
        _ = cache.getOrParse(code2, filePath: "/test/Rare.swift")
        
        // Add third → triggers eviction of lowest priority (Rare)
        _ = cache.getOrParse(code3, filePath: "/test/Other.swift")
        
        // Access BaseModel → should still be cached (high priority)
        _ = cache.getOrParse(code1, filePath: "/test/BaseModel.swift")
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("SECONDARY hits: 1"))
        XCTAssertTrue(stats.contains("Priority evictions: 1"))
    }
    
    // MARK: - Early Release
    
    func testEarlyRelease_FreesFromPrimary() {
        let cache = TwoTierASTCache(logger: makeLogger())
        cache.beginExtraction()
        
        let path = "/test/Model.swift"
        cache.registerMacroFile(path)
        cache.beginProcessing(filePath: path)
        
        let code = "struct Model {}"
        _ = cache.getOrParse(code, filePath: path) // cache in PRIMARY
        
        cache.endProcessing(filePath: path) // early release
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("Early releases: 1"))
        
        // After release, accessing again should be a miss (goes to SECONDARY now)
        _ = cache.getOrParse(code, filePath: path)
        let stats2 = cache.statistics
        XCTAssertTrue(stats2.contains("Misses: 2"))
    }
    
    // MARK: - Phase Management
    
    func testRegisterMacroFile_RoutesToPrimary() {
        let cache = TwoTierASTCache(logger: makeLogger())
        cache.beginExtraction()
        
        let macroPath = "/test/Root.swift"
        let nonMacroPath = "/test/Base.swift"
        
        cache.registerMacroFile(macroPath)
        cache.beginProcessing(filePath: macroPath)
        
        _ = cache.getOrParse("struct Root {}", filePath: macroPath)
        _ = cache.getOrParse("class Base {}", filePath: nonMacroPath)
        
        // Access again
        _ = cache.getOrParse("struct Root {}", filePath: macroPath)
        _ = cache.getOrParse("class Base {}", filePath: nonMacroPath)
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("PRIMARY hits: 1"))
        XCTAssertTrue(stats.contains("SECONDARY hits: 1"))
    }
}
