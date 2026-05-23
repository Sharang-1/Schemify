import Foundation

/// Builds the relationship graph by coordinating between IndexStoreDB and SwiftSyntax
class GraphBuilder {
    private let indexManager: IndexStoreManager
    private let sourceRoot: String
    private let parser: SwiftFileParser
    private let logger: Logger
    private let cycleDetector: CycleDetector
    private let symbolProcessor: SymbolProcessor
    private let profiler: PerformanceProfiler?
    private let fileCache: TwoTierFileCache?
    private let astCache: TwoTierASTCache?
    private let symbolCache: SymbolCache?
    
    init(indexManager: IndexStoreManager, sourceRoot: String, logger: Logger,
         fileCache: TwoTierFileCache? = nil, astCache: TwoTierASTCache? = nil,
         symbolCache: SymbolCache? = nil, profiler: PerformanceProfiler? = nil) {
        self.indexManager = indexManager
        self.sourceRoot = sourceRoot
        self.parser = SwiftFileParser(logger: logger, fileCache: fileCache, astCache: astCache)
        self.logger = logger
        self.cycleDetector = CycleDetector()
        self.profiler = profiler
        self.fileCache = fileCache
        self.astCache = astCache
        self.symbolCache = symbolCache
        self.symbolProcessor = SymbolProcessor(
            indexManager: indexManager,
            sourceRoot: sourceRoot,
            parser: parser,
            cycleDetector: cycleDetector,
            logger: logger,
            fileCache: fileCache,
            astCache: astCache
        )
    }
    
    /// Build the complete relationship graph starting from root symbols with their parameters (serial)
    /// - Parameter rootSymbolsWithParams: Symbols annotated with the root macro and their parameters
    /// - Returns: The complete model graph
    func buildGraph(from rootSymbolsWithParams: [(symbol: IndexedSymbol, parameters: [String: Any])]) throws -> ModelGraph {
        var rootNodes: [ModelNode] = []
        
        for (symbol, parameters) in rootSymbolsWithParams {
            logger.info("Processing root symbol: \(symbol.name)")
            
            // Extract schema ID from parameters
            let schemaId = parameters["key"] as? String
            if let schemaId = schemaId {
                logger.debug("  Schema ID: \(schemaId)")
            }
            
            // Reset visited set for each root (they can share types)
            cycleDetector.resetVisited()
            
            if let node = try symbolProcessor.processSymbol(symbol, schemaId: schemaId, depth: 0) {
                rootNodes.append(node)
            }
        }
        
        return ModelGraph(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            roots: rootNodes
        )
    }
    
    /// Build the complete relationship graph with parallel processing of root symbols
    /// Each root model is processed concurrently with its own CycleDetector.
    /// Shared caches (file, AST, symbol) are thread-safe.
    /// - Parameter rootSymbolsWithParams: Symbols annotated with the root macro and their parameters
    /// - Returns: The complete model graph
    func buildGraphParallel(from rootSymbolsWithParams: [(symbol: IndexedSymbol, parameters: [String: Any])]) throws -> ModelGraph {
        let count = rootSymbolsWithParams.count
        
        // For small workloads, fall back to serial (overhead not worth it)
        if count <= 2 {
            return try buildGraph(from: rootSymbolsWithParams)
        }
        
        logger.info("Processing \(count) root symbols in parallel...")
        
        // Thread-safe collection of results
        let lock = NSLock()
        var results: [(index: Int, node: ModelNode)] = []
        var errors: [Error] = []
        
        // Use DispatchGroup + concurrent queue
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "com.modelgraph.parallel", attributes: .concurrent)
        
        for (index, (symbol, parameters)) in rootSymbolsWithParams.enumerated() {
            group.enter()
            queue.async { [self] in
                defer { group.leave() }
                
                let schemaId = parameters["key"] as? String
                
                // Each task gets its own CycleDetector and SymbolProcessor (not thread-safe)
                let localCycleDetector = CycleDetector()
                let localParser = SwiftFileParser(logger: self.logger, fileCache: self.fileCache, astCache: self.astCache)
                let localProcessor = SymbolProcessor(
                    indexManager: self.indexManager,
                    sourceRoot: self.sourceRoot,
                    parser: localParser,
                    cycleDetector: localCycleDetector,
                    logger: self.logger,
                    fileCache: self.fileCache,
                    astCache: self.astCache
                )
                
                do {
                    if let node = try localProcessor.processSymbol(symbol, schemaId: schemaId, depth: 0) {
                        lock.lock()
                        results.append((index: index, node: node))
                        lock.unlock()
                    }
                } catch {
                    lock.lock()
                    errors.append(error)
                    lock.unlock()
                    self.logger.warning("Failed to process \(symbol.name): \(error.localizedDescription)")
                }
            }
        }
        
        group.wait()
        
        // If all tasks errored, throw the first error
        if results.isEmpty && !errors.isEmpty {
            throw errors[0]
        }
        
        // Sort results by original index to maintain deterministic output order
        let rootNodes = results.sorted { $0.index < $1.index }.map { $0.node }
        
        logger.info("Parallel processing complete: \(rootNodes.count)/\(count) symbols processed")
        
        return ModelGraph(
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            roots: rootNodes
        )
    }
    
    /// Process a single symbol (exposed for advanced use cases)
    func processSymbol(
        _ symbol: IndexedSymbol,
        schemaId: String? = nil,
        depth: Int,
        isPolymorphic: Bool = false,
        polymorphicDepth: Int = 0
    ) throws -> ModelNode? {
        return try symbolProcessor.processSymbol(
            symbol,
            schemaId: schemaId,
            depth: depth,
            isPolymorphic: isPolymorphic,
            polymorphicDepth: polymorphicDepth
        )
    }
}
