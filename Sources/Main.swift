import ArgumentParser
import Foundation

@main
struct Schemify: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "schemify",
        abstract: "Generates JSON Schema from Swift models annotated with @RootModel",
        version: "1.0.0"
    )
    
    @Option(name: .shortAndLong, help: "Path to the DerivedData folder or IndexStore location")
    var indexPath: String?
    
    @Option(name: .shortAndLong, help: "Path to the source files directory")
    var sourcePath: String
    
    @Option(name: .long, help: "Name of the protocol or macro/annotation to search for (default: RootModel)")
    var symbolName: String = "RootModel"
    
    @Flag(name: .long, help: "Force macro-only detection (skip protocol conformance search)")
    var macroOnly: Bool = false
    
    @Option(name: .shortAndLong, help: "Output file path for JSON (default: schema.json)")
    var output: String?
    
    @Flag(name: .shortAndLong, help: "Enable verbose logging")
    var verbose: Bool = false
    
    @Flag(name: .long, help: "Output in JSON Schema format (https://json-schema.org/)")
    var jsonSchema: Bool = false
    
    @Flag(name: .long, help: "Process root models in parallel (faster for 3+ root models)")
    var parallel: Bool = false
    
    mutating func run() throws {
        let logger = Logger(verbose: verbose)
        
        // Initialize performance profiler and caches
        let profiler = PerformanceProfiler(logger: logger)
        let fileCache = TwoTierFileCache()
        let astCache = TwoTierASTCache(logger: logger)
        let symbolCache = SymbolCache(logger: logger)
        
        profiler.startTiming("Total Execution")
        
        // Determine index store path
        let indexStorePath: String
        if let providedPath = indexPath {
            indexStorePath = providedPath
        } else {
            // Try to find default Xcode DerivedData location
            indexStorePath = try findDefaultIndexStore(logger: logger)
        }
        
        logger.info("Scanning source files at: \(sourcePath)")
        
        if macroOnly {
            logger.info("Looking for macro: @\(symbolName)")
        } else {
            logger.info("Looking for protocol conformance: \(symbolName)")
        }
        
        let rootSymbolsWithParams: [(symbol: IndexedSymbol, parameters: [String: Any])]
        let indexManager: IndexStoreManager
        
        if macroOnly {
            // Phase 1: Fast SwiftSyntax scan (no IndexStore needed yet)
            logger.info("=== Phase 1: Fast file scan with SwiftSyntax ===")
            fileCache.beginDiscovery()
            astCache.beginDiscovery()
            
            let quickMacroRepository = try profiler.measure("Macro Discovery") {
                try MacroRepository(logger: logger, indexManager: nil)
            }
            let usages = quickMacroRepository.findAllMacroUsages(macroName: symbolName, sourcePath: sourcePath)
            
            if usages.isEmpty {
                logger.warning("No @\(symbolName) annotations found in source files")
                print("{\"roots\": []}")
                return
            }
            
            logger.info("Found \(usages.count) @\(symbolName) annotation(s)")
            
            // Register macro files with caches
            for usage in usages {
                astCache.registerMacroFile(usage.filePath)
                if let content = try? String(contentsOfFile: usage.filePath, encoding: .utf8) {
                    fileCache.handleDiscovery(filePath: usage.filePath, content: content, hasMacro: true)
                }
            }
            
            // Transition to extraction phase
            fileCache.beginExtraction()
            astCache.beginExtraction()
            
            // Phase 2: Initialize IndexStore to resolve symbols
            logger.info("=== Phase 2: Initialize IndexStore for symbol resolution ===")
            logger.info("Using index store at: \(indexStorePath)")
            
            indexManager = try profiler.measure("IndexStore Init") {
                try IndexStoreManager(
                    indexStorePath: indexStorePath,
                    sourceRoot: sourcePath,
                    logger: logger,
                    symbolCache: symbolCache,
                    fileCache: fileCache,
                    astCache: astCache
                )
            }
            
            // Resolve the usages we already found
            let macroRepositoryWithIndex = try MacroRepository(logger: logger, indexManager: indexManager)
            rootSymbolsWithParams = try macroRepositoryWithIndex.resolveUsagesToSymbols(usages)
            logger.info("Resolved \(rootSymbolsWithParams.count) symbols annotated with @\(symbolName)")
        } else {
            // Protocol conformance requires IndexStore from the start
            fileCache.beginExtraction()
            astCache.beginExtraction()
            
            logger.info("Using index store at: \(indexStorePath)")
            indexManager = try profiler.measure("IndexStore Init") {
                try IndexStoreManager(
                    indexStorePath: indexStorePath,
                    sourceRoot: sourcePath,
                    logger: logger,
                    symbolCache: symbolCache,
                    fileCache: fileCache,
                    astCache: astCache
                )
            }
            
            let rootSymbols = try indexManager.findSymbolsConformingToProtocol(protocolName: symbolName)
            rootSymbolsWithParams = rootSymbols.map { (symbol: $0, parameters: [:] as [String: Any]) }
            logger.info("Found \(rootSymbolsWithParams.count) symbols conforming to \(symbolName)")
        }
        
        if rootSymbolsWithParams.isEmpty {
            if macroOnly {
                logger.warning("No symbols found with @\(symbolName) annotation")
            } else {
                logger.warning("No symbols found conforming to \(symbolName) protocol")
            }
            print("{\"roots\": []}")
            return
        }
        
        // Phase 2 & 3: Build the relationship graph
        let graphBuilder = GraphBuilder(
            indexManager: indexManager,
            sourceRoot: sourcePath,
            logger: logger,
            fileCache: fileCache,
            astCache: astCache,
            symbolCache: symbolCache,
            profiler: profiler
        )
        
        let graph = try profiler.measure("Graph Building") {
            if parallel {
                logger.info("Using parallel processing mode")
                return try graphBuilder.buildGraphParallel(from: rootSymbolsWithParams)
            } else {
                return try graphBuilder.buildGraph(from: rootSymbolsWithParams)
            }
        }
        
        // Phase 4: Output as JSON or JSON Schema
        let jsonString: String
        if jsonSchema {
            logger.info("Converting to JSON Schema format...")
            jsonString = JSONSchemaConverter.convert(graph)
        } else {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let jsonData = try encoder.encode(graph)
            jsonString = String(data: jsonData, encoding: .utf8) ?? "{}"
        }
        
        // Determine output path - default to schema.json in source location
        let outputPath: String
        if let providedOutput = output {
            outputPath = providedOutput
        } else {
            // Save to source location as schema.json
            let fileName = "schema.json"
            outputPath = (sourcePath as NSString).appendingPathComponent(fileName)
        }
        
        try jsonString.write(toFile: outputPath, atomically: true, encoding: .utf8)
        logger.info("Graph written to: \(outputPath)")
        print("✅ Model graph saved to: \(outputPath)")
        
        profiler.stopTiming("Total Execution")
        
        // Print performance report and cache statistics when verbose
        if verbose {
            profiler.printReport()
            print("\n📈 Cache Statistics:")
            print(fileCache.statistics)
            print(astCache.statistics)
            print(symbolCache.statistics)
        }
    }
    
    private func findDefaultIndexStore(logger: Logger) throws -> String {
        let homeDir = FileManager.default.homeDirectoryForCurrentUser
        let derivedDataPath = homeDir
            .appendingPathComponent("Library/Developer/Xcode/DerivedData")
        
        logger.info("Searching for index store in DerivedData: \(derivedDataPath.path)")
        
        let contents = try FileManager.default.contentsOfDirectory(
            at: derivedDataPath,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        
        // Find the most recently modified project folder
        var mostRecent: (url: URL, date: Date)?
        
        for folder in contents {
            let indexPath = folder
                .appendingPathComponent("Index.noindex/DataStore")
            
            if FileManager.default.fileExists(atPath: indexPath.path) {
                let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
                if let modDate = attributes[.modificationDate] as? Date {
                    if mostRecent == nil || modDate > mostRecent!.date {
                        mostRecent = (indexPath, modDate)
                    }
                }
            }
        }
        
        guard let found = mostRecent else {
            throw GraphGeneratorError.indexStoreNotFound(
                "Could not find Index.noindex/DataStore in any DerivedData folder"
            )
        }
        
        return found.url.path
    }
}
