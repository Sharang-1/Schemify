import XCTest
@testable import Schemify

final class SymbolCacheTests: XCTestCase {
    
    private func makeLogger() -> Logger {
        return Logger(verbose: false)
    }
    
    private func makeSymbol(name: String, usr: String, filePath: String = "/test/file.swift") -> IndexedSymbol {
        return IndexedSymbol(
            name: name,
            usr: usr,
            kind: .struct,
            filePath: filePath,
            line: 1,
            column: 1
        )
    }
    
    // MARK: - Store and Retrieve
    
    func testStore_AndRetrieveByName() {
        let cache = SymbolCache(logger: makeLogger())
        let symbol = makeSymbol(name: "User", usr: "s:4User")
        
        cache.store(symbol)
        
        let result = cache.getOrFetch(byName: "User") { nil }
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.name, "User")
        XCTAssertEqual(result?.usr, "s:4User")
    }
    
    func testStore_AndRetrieveByUSR() {
        let cache = SymbolCache(logger: makeLogger())
        let symbol = makeSymbol(name: "Order", usr: "s:5Order")
        
        cache.store(symbol)
        
        let result = cache.getOrFetch(byUSR: "s:5Order") { nil }
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.name, "Order")
    }
    
    func testStore_AndRetrieveByScopedName() {
        let cache = SymbolCache(logger: makeLogger())
        let symbol = makeSymbol(name: "Model", usr: "s:5Model", filePath: "/src/Model.swift")
        
        cache.store(symbol)
        
        let result = cache.getOrFetch(byName: "Model", inFile: "/src/Model.swift") { nil }
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.filePath, "/src/Model.swift")
    }
    
    // MARK: - Cache Miss with Fetcher
    
    func testCacheMiss_UsesFetcher() {
        let cache = SymbolCache(logger: makeLogger())
        
        let fetchedSymbol = makeSymbol(name: "Product", usr: "s:7Product")
        
        let result = cache.getOrFetch(byName: "Product") { fetchedSymbol }
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.name, "Product")
        
        // Should now be cached — fetcher won't be called again
        var fetcherCalled = false
        let result2 = cache.getOrFetch(byName: "Product") {
            fetcherCalled = true
            return nil
        }
        XCTAssertNotNil(result2)
        XCTAssertFalse(fetcherCalled)
    }
    
    func testCacheMiss_FetcherReturnsNil() {
        let cache = SymbolCache(logger: makeLogger())
        
        let result = cache.getOrFetch(byName: "Unknown") { nil }
        XCTAssertNil(result)
    }
    
    // MARK: - Preload
    
    func testPreload_MultipleSymbols() {
        let cache = SymbolCache(logger: makeLogger())
        
        let symbols = [
            makeSymbol(name: "A", usr: "s:1A"),
            makeSymbol(name: "B", usr: "s:1B"),
            makeSymbol(name: "C", usr: "s:1C")
        ]
        
        cache.preload(symbols)
        
        XCTAssertNotNil(cache.getOrFetch(byName: "A") { nil })
        XCTAssertNotNil(cache.getOrFetch(byName: "B") { nil })
        XCTAssertNotNil(cache.getOrFetch(byName: "C") { nil })
    }
    
    // MARK: - Statistics
    
    func testStatistics_TracksHitsAndMisses() {
        let cache = SymbolCache(logger: makeLogger())
        let symbol = makeSymbol(name: "Foo", usr: "s:3Foo")
        
        cache.store(symbol)
        
        _ = cache.getOrFetch(byName: "Foo") { nil }      // hit
        _ = cache.getOrFetch(byName: "Foo") { nil }      // hit
        _ = cache.getOrFetch(byName: "Bar") { nil }      // miss
        
        let stats = cache.statistics
        XCTAssertTrue(stats.contains("Hits: 2"))
        XCTAssertTrue(stats.contains("Misses: 1"))
    }
    
    // MARK: - File Layer
    
    func testGetSymbolsInFile() {
        let cache = SymbolCache(logger: makeLogger())
        
        let s1 = makeSymbol(name: "A", usr: "s:1A", filePath: "/src/models.swift")
        let s2 = makeSymbol(name: "B", usr: "s:1B", filePath: "/src/models.swift")
        let s3 = makeSymbol(name: "C", usr: "s:1C", filePath: "/src/other.swift")
        
        cache.preload([s1, s2, s3])
        
        let results = cache.getSymbols(inFile: "/src/models.swift")
        XCTAssertEqual(results.count, 2)
        XCTAssertTrue(results.contains(where: { $0.name == "A" }))
        XCTAssertTrue(results.contains(where: { $0.name == "B" }))
    }
    
    // MARK: - Duplicate Handling
    
    func testDuplicateName_FirstWins() {
        let cache = SymbolCache(logger: makeLogger())
        
        let s1 = makeSymbol(name: "Dup", usr: "s:Dup1", filePath: "/a.swift")
        let s2 = makeSymbol(name: "Dup", usr: "s:Dup2", filePath: "/b.swift")
        
        cache.store(s1)
        cache.store(s2)
        
        // Name lookup returns first stored
        let result = cache.getOrFetch(byName: "Dup") { nil }
        XCTAssertEqual(result?.usr, "s:Dup1")
        
        // But scoped lookup finds the right one
        let scoped = cache.getOrFetch(byName: "Dup", inFile: "/b.swift") { nil }
        XCTAssertEqual(scoped?.usr, "s:Dup2")
    }
}
