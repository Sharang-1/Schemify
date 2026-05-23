import Foundation
import SwiftSyntax
import SwiftParser

/// Two-tier AST cache with PRIMARY (current working set) and SECONDARY (base classes)
///
/// PRIMARY: Small working set for the file currently being processed (early release).
/// SECONDARY: Large LRU cache with priority-based eviction for inheritance/base class ASTs.
/// The "inverted pyramid" design makes SECONDARY larger because base classes are reused 80-200×.
class TwoTierASTCache {
    // PRIMARY: Minimal working set (current file being processed)
    private var primaryCache: [String: SourceFileSyntax] = [:]
    private let maxPrimaryWorking: Int = 10
    
    // SECONDARY: Base class ASTs with priority-based eviction
    private var secondaryCache: [String: SourceFileSyntax] = [:]
    private var secondaryAccessOrder: [String] = []
    private let maxSecondarySize: Int
    
    // Macro file tracking
    private var macroFiles: Set<String> = []
    
    // Early release tracking
    private var activeProcessing: Set<String> = []
    
    // Priority tracking for SECONDARY eviction
    private var staticPriority: [String: Int] = [:]
    private var dynamicPriority: [String: Int] = [:]
    
    // Phase management
    private var currentPhase: ProcessingPhase = .discovery
    
    // Statistics
    private(set) var primaryHits: Int = 0
    private(set) var secondaryHits: Int = 0
    private(set) var misses: Int = 0
    private(set) var earlyReleases: Int = 0
    private(set) var evictions: Int = 0
    
    private let lock = NSLock()
    private let logger: Logger
    
    init(maxSecondarySize: Int = 200, logger: Logger) {
        self.maxSecondarySize = maxSecondarySize
        self.logger = logger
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
    
    /// Register a file as containing a macro (routes to PRIMARY)
    func registerMacroFile(_ filePath: String) {
        lock.lock()
        defer { lock.unlock() }
        macroFiles.insert(filePath)
    }
    
    // MARK: - Priority Management
    
    /// Pre-compute static priorities based on inheritance child counts
    func initializeStaticPriorities(_ priorities: [String: Int]) {
        lock.lock()
        defer { lock.unlock() }
        staticPriority = priorities
        
        let topFiles = priorities.sorted { $0.value > $1.value }.prefix(5)
        for (file, count) in topFiles {
            let name = (file as NSString).lastPathComponent
            logger.debug("  [ASTCache] Priority: \(name) → \(count) children")
        }
    }
    
    // MARK: - Early Release Lifecycle
    
    /// Mark a file as actively being processed
    func beginProcessing(filePath: String) {
        lock.lock()
        defer { lock.unlock() }
        activeProcessing.insert(filePath)
    }
    
    /// Release a file from PRIMARY after processing completes
    func endProcessing(filePath: String) {
        lock.lock()
        defer { lock.unlock() }
        
        activeProcessing.remove(filePath)
        
        if primaryCache.removeValue(forKey: filePath) != nil {
            earlyReleases += 1
        }
    }
    
    // MARK: - AST Retrieval
    
    /// Get or parse AST: tries PRIMARY → SECONDARY → parse
    func getOrParse(_ sourceCode: String, filePath: String?) -> SourceFileSyntax {
        guard let path = filePath else {
            return Parser.parse(source: sourceCode)
        }
        
        lock.lock()
        defer { lock.unlock() }
        
        let isMacroFile = macroFiles.contains(path)
        
        // Try PRIMARY (actively processing macro files)
        if isMacroFile, let cached = primaryCache[path] {
            primaryHits += 1
            return cached
        }
        
        // Try SECONDARY (inheritance/base class files)
        if let cached = secondaryCache[path] {
            secondaryHits += 1
            dynamicPriority[path, default: 0] += 1
            updateSecondaryAccessOrder(for: path)
            return cached
        }
        
        // Cache miss - parse
        misses += 1
        let ast = Parser.parse(source: sourceCode)
        
        // Route to appropriate tier
        if isMacroFile && activeProcessing.contains(path) {
            cacheInPrimary(filePath: path, ast: ast)
        } else {
            dynamicPriority[path, default: 0] += 1
            cacheInSecondary(filePath: path, ast: ast)
        }
        
        return ast
    }
    
    // MARK: - PRIMARY Cache Management
    
    private func cacheInPrimary(filePath: String, ast: SourceFileSyntax) {
        primaryCache[filePath] = ast
        
        // Safety: if PRIMARY grows too large, evict oldest
        if primaryCache.count > maxPrimaryWorking {
            if let oldest = primaryCache.keys.first(where: { !activeProcessing.contains($0) }) {
                primaryCache.removeValue(forKey: oldest)
            }
        }
    }
    
    // MARK: - SECONDARY Cache Management (Priority-Based Eviction)
    
    private func cacheInSecondary(filePath: String, ast: SourceFileSyntax) {
        if secondaryCache[filePath] != nil {
            updateSecondaryAccessOrder(for: filePath)
            return
        }
        
        secondaryCache[filePath] = ast
        secondaryAccessOrder.append(filePath)
        
        if secondaryCache.count > maxSecondarySize {
            evictLowestPriority()
        }
    }
    
    private func updateSecondaryAccessOrder(for filePath: String) {
        if let index = secondaryAccessOrder.firstIndex(of: filePath) {
            secondaryAccessOrder.remove(at: index)
        }
        secondaryAccessOrder.append(filePath)
    }
    
    /// Evict the file with the lowest priority score
    private func evictLowestPriority() {
        guard !secondaryCache.isEmpty else { return }
        
        var lowestPath: String?
        var lowestScore = Int.max
        
        for path in secondaryCache.keys {
            let score = calculatePriority(filePath: path)
            if score < lowestScore {
                lowestScore = score
                lowestPath = path
            }
        }
        
        if let pathToEvict = lowestPath {
            secondaryCache.removeValue(forKey: pathToEvict)
            if let index = secondaryAccessOrder.firstIndex(of: pathToEvict) {
                secondaryAccessOrder.remove(at: index)
            }
            dynamicPriority.removeValue(forKey: pathToEvict)
            evictions += 1
        }
    }
    
    /// Calculate priority: 70% static (inheritance) + 30% dynamic (access count)
    private func calculatePriority(filePath: String) -> Int {
        let staticScore = staticPriority[filePath] ?? 0
        let dynamicScore = dynamicPriority[filePath] ?? 0
        return Int(Double(staticScore) * 0.7 + Double(dynamicScore) * 0.3)
    }
    
    // MARK: - Statistics
    
    var statistics: String {
        lock.lock()
        defer { lock.unlock() }
        
        let total = primaryHits + secondaryHits + misses
        let hitRate = total > 0 ? Double(primaryHits + secondaryHits) / Double(total) * 100 : 0
        
        return """
        ASTCache:
          PRIMARY: \(primaryCache.count)/\(maxPrimaryWorking) files (working set)
          SECONDARY: \(secondaryCache.count)/\(maxSecondarySize) files (priority LRU)
          Hits: \(primaryHits + secondaryHits) (\(String(format: "%.1f", hitRate))% hit rate)
            - PRIMARY hits: \(primaryHits)
            - SECONDARY hits: \(secondaryHits)
          Misses: \(misses)
          Early releases: \(earlyReleases)
          Priority evictions: \(evictions)
        """
    }
}
