import Foundation

/// Unified symbol cache with multiple lookup layers for O(1) symbol resolution
///
/// Replaces O(n) IndexStore scans with hash lookups across 4 layers:
/// - By name: `"User"` → IndexedSymbol
/// - By USR: `"s:4User"` → IndexedSymbol
/// - By scoped name (name+file): fast lookup when file path is known
/// - By file: all symbols in a given file
class SymbolCache {
    // Layer 1: Name → Symbol (first match)
    private var byName: [String: IndexedSymbol] = [:]
    
    // Layer 2: USR → Symbol (exact match)
    private var byUSR: [String: IndexedSymbol] = [:]
    
    // Layer 3: Scoped (name + file) → Symbol
    private var byScoped: [String: IndexedSymbol] = [:]
    
    // Layer 4: File → [Symbol]
    private var byFile: [String: [IndexedSymbol]] = [:]
    
    // Statistics
    private(set) var hits: Int = 0
    private(set) var misses: Int = 0
    
    private let lock = NSLock()
    private let logger: Logger
    
    init(logger: Logger) {
        self.logger = logger
    }
    
    // MARK: - Scoped Key Generation
    
    private func scopedKey(name: String, file: String) -> String {
        return "\(name)@\(file)"
    }
    
    // MARK: - Cache Population
    
    /// Store a symbol in all applicable layers
    func store(_ symbol: IndexedSymbol) {
        lock.lock()
        defer { lock.unlock() }
        
        // Layer 1: by name (first wins)
        if byName[symbol.name] == nil {
            byName[symbol.name] = symbol
        }
        
        // Layer 2: by USR (always unique)
        byUSR[symbol.usr] = symbol
        
        // Layer 3: by scoped name
        let key = scopedKey(name: symbol.name, file: symbol.filePath)
        byScoped[key] = symbol
        
        // Layer 4: by file
        byFile[symbol.filePath, default: []].append(symbol)
    }
    
    /// Preload multiple symbols into cache
    func preload(_ symbols: [IndexedSymbol]) {
        for symbol in symbols {
            store(symbol)
        }
    }
    
    // MARK: - Lookup Operations
    
    /// Look up by name with optional file filter, using fetcher on cache miss
    func getOrFetch(byName name: String, inFile filePath: String? = nil, fetcher: () -> IndexedSymbol?) -> IndexedSymbol? {
        lock.lock()
        defer { lock.unlock() }
        
        // Try scoped lookup if file provided
        if let file = filePath {
            let key = scopedKey(name: name, file: file)
            if let cached = byScoped[key] {
                hits += 1
                return cached
            }
        }
        
        // Try name lookup
        if let cached = byName[name] {
            // If file filter specified, verify match
            if let file = filePath, cached.filePath != file {
                // Name exists but in different file - try fetcher
            } else {
                hits += 1
                return cached
            }
        }
        
        // Cache miss - use fetcher
        misses += 1
        if let symbol = fetcher() {
            storeUnlocked(symbol)
            return symbol
        }
        
        return nil
    }
    
    /// Look up by USR, using fetcher on cache miss
    func getOrFetch(byUSR usr: String, fetcher: () -> IndexedSymbol?) -> IndexedSymbol? {
        lock.lock()
        defer { lock.unlock() }
        
        if let cached = byUSR[usr] {
            hits += 1
            return cached
        }
        
        // Cache miss
        misses += 1
        if let symbol = fetcher() {
            storeUnlocked(symbol)
            return symbol
        }
        
        return nil
    }
    
    /// Get all symbols in a file (no fetcher - returns what's cached)
    func getSymbols(inFile filePath: String) -> [IndexedSymbol] {
        lock.lock()
        defer { lock.unlock() }
        return byFile[filePath] ?? []
    }
    
    // MARK: - Internal (caller already holds lock)
    
    private func storeUnlocked(_ symbol: IndexedSymbol) {
        if byName[symbol.name] == nil {
            byName[symbol.name] = symbol
        }
        byUSR[symbol.usr] = symbol
        let key = scopedKey(name: symbol.name, file: symbol.filePath)
        byScoped[key] = symbol
        byFile[symbol.filePath, default: []].append(symbol)
    }
    
    // MARK: - Statistics
    
    var statistics: String {
        lock.lock()
        defer { lock.unlock() }
        
        let total = hits + misses
        let hitRate = total > 0 ? Double(hits) / Double(total) * 100 : 0
        let totalSymbols = byUSR.count
        
        return """
        SymbolCache:
          Cached symbols: \(totalSymbols)
          Unique names: \(byName.count)
          Files tracked: \(byFile.count)
          Hits: \(hits) (\(String(format: "%.1f", hitRate))% hit rate)
          Misses: \(misses)
        """
    }
}
