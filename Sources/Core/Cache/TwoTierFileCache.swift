import Foundation

/// Processing phase for cache behavior management
enum ProcessingPhase {
    case discovery
    case extraction
}

/// Two-tier file content cache with PRIMARY (macro files) and SECONDARY (inheritance files)
///
/// PRIMARY: Stores content of files with macros detected during discovery.
/// SECONDARY: LRU cache for inheritance/base class files accessed during extraction.
/// Early release: Files can be released from PRIMARY immediately after processing.
class TwoTierFileCache {
    // PRIMARY: macro file content (generous, content is cheap)
    private var primaryCache: [String: String] = [:]
    private let maxPrimarySize: Int
    
    // SECONDARY: inheritance file content (LRU eviction)
    private var secondaryCache: [String: String] = [:]
    private var secondaryAccessOrder: [String] = []
    private let maxSecondarySize: Int
    
    // Early release tracking
    private var activeProcessing: Set<String> = []
    
    // Phase management
    private var currentPhase: ProcessingPhase = .discovery
    
    // Statistics
    private(set) var primaryHits: Int = 0
    private(set) var secondaryHits: Int = 0
    private(set) var misses: Int = 0
    private(set) var earlyReleases: Int = 0
    
    private let lock = NSLock()
    
    init(maxPrimarySize: Int = 300, maxSecondarySize: Int = 200) {
        self.maxPrimarySize = maxPrimarySize
        self.maxSecondarySize = maxSecondarySize
    }
    
    // MARK: - Phase Management
    
    func beginDiscovery() {
        lock.lock()
        defer { lock.unlock() }
        currentPhase = .discovery
    }
    
    func beginExtraction() {
        lock.lock()
        defer { lock.unlock() }
        currentPhase = .extraction
    }
    
    // MARK: - Discovery Phase
    
    /// Cache a file during discovery if it contains a macro
    func handleDiscovery(filePath: String, content: String, hasMacro: Bool) {
        lock.lock()
        defer { lock.unlock() }
        
        guard currentPhase == .discovery else { return }
        
        if hasMacro {
            guard primaryCache.count < maxPrimarySize else { return }
            primaryCache[filePath] = content
        }
    }
    
    // MARK: - Early Release Lifecycle
    
    /// Mark a file as actively being processed
    func beginProcessing(filePath: String) {
        lock.lock()
        defer { lock.unlock() }
        activeProcessing.insert(filePath)
    }
    
    /// Release a file from PRIMARY cache after processing completes
    func endProcessing(filePath: String) {
        lock.lock()
        defer { lock.unlock() }
        
        activeProcessing.remove(filePath)
        
        if primaryCache.removeValue(forKey: filePath) != nil {
            earlyReleases += 1
        }
    }
    
    // MARK: - Content Retrieval
    
    /// Get file content: tries PRIMARY → SECONDARY → disk
    func getContent(at filePath: String) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        
        // Try PRIMARY (macro files)
        if let cached = primaryCache[filePath] {
            primaryHits += 1
            return cached
        }
        
        // Try SECONDARY (inheritance files)
        if let cached = secondaryCache[filePath] {
            secondaryHits += 1
            updateSecondaryAccessOrder(for: filePath)
            return cached
        }
        
        // Cache miss - read from disk
        misses += 1
        let content = try String(contentsOfFile: filePath, encoding: .utf8)
        
        // Cache in SECONDARY during extraction phase
        if currentPhase == .extraction {
            cacheInSecondary(filePath: filePath, content: content)
        }
        
        return content
    }
    
    // MARK: - SECONDARY Cache Management
    
    private func cacheInSecondary(filePath: String, content: String) {
        if secondaryCache[filePath] != nil {
            updateSecondaryAccessOrder(for: filePath)
            return
        }
        
        secondaryCache[filePath] = content
        secondaryAccessOrder.append(filePath)
        
        if secondaryCache.count > maxSecondarySize {
            evictSecondaryLRU()
        }
    }
    
    private func updateSecondaryAccessOrder(for filePath: String) {
        if let index = secondaryAccessOrder.firstIndex(of: filePath) {
            secondaryAccessOrder.remove(at: index)
        }
        secondaryAccessOrder.append(filePath)
    }
    
    private func evictSecondaryLRU() {
        guard let lru = secondaryAccessOrder.first else { return }
        secondaryCache.removeValue(forKey: lru)
        secondaryAccessOrder.removeFirst()
    }
    
    // MARK: - Statistics
    
    var statistics: String {
        lock.lock()
        defer { lock.unlock() }
        
        let total = primaryHits + secondaryHits + misses
        let hitRate = total > 0 ? Double(primaryHits + secondaryHits) / Double(total) * 100 : 0
        
        return """
        FileContentCache:
          PRIMARY: \(primaryCache.count)/\(maxPrimarySize) files cached
          SECONDARY: \(secondaryCache.count)/\(maxSecondarySize) files (LRU)
          Hits: \(primaryHits + secondaryHits) (\(String(format: "%.1f", hitRate))% hit rate)
            - PRIMARY hits: \(primaryHits)
            - SECONDARY hits: \(secondaryHits)
          Misses: \(misses)
          Early releases: \(earlyReleases)
        """
    }
}
