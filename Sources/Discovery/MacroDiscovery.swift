import Foundation
import IndexStoreDB

/// Discovery service for finding types annotated with specific macros
class MacroDiscovery {
    private let indexStore: IndexStoreDB
    private let symbolRepository: SymbolRepository
    private let sourceRoot: String
    private let logger: Logger
    
    init(indexStore: IndexStoreDB, symbolRepository: SymbolRepository, sourceRoot: String, logger: Logger) {
        self.indexStore = indexStore
        self.symbolRepository = symbolRepository
        self.sourceRoot = sourceRoot
        self.logger = logger
    }
    
    // MARK: - Macro Discovery
    
    /// Find all symbols annotated with a specific macro
    /// - Parameter macroName: The macro name to search for (e.g., "RootModel")
    /// - Returns: Array of indexed symbols with the macro annotation
    func findSymbolsAnnotated(with macroName: String) throws -> [IndexedSymbol] {
        var foundSymbols: [IndexedSymbol] = []
        
        logger.debug("=== Starting macro search for: @\(macroName) ===")
        logger.debug("Source root: \(sourceRoot)")
        
        // Approach 1: Search for the macro symbol in the index
        logger.debug("Approach 1: Searching index for macro references...")
        var macroOccurrenceCount = 0
        
        indexStore.forEachCanonicalSymbolOccurrence(
            containing: macroName,
            anchorStart: true,
            anchorEnd: true,
            subsequence: false,
            ignoreCase: false
        ) { [self] occurrence in
            macroOccurrenceCount += 1
            let symbol = occurrence.symbol
            self.logger.debug("  Found occurrence: '\(symbol.name)' kind=\(symbol.kind) roles=\(occurrence.roles) at \(occurrence.location.path):\(occurrence.location.line)")
            
            // We're looking for references to the macro (where it's applied)
            if occurrence.roles.contains(.reference) {
                self.logger.debug("    -> This is a macro reference!")
                
                // Now we need to find what symbol this macro is attached to
                if let annotatedSymbol = self.symbolRepository.findSymbolNearLocation(
                    filePath: occurrence.location.path,
                    line: occurrence.location.line
                ) {
                    self.logger.debug("    -> Found annotated symbol: \(annotatedSymbol.name)")
                    foundSymbols.append(annotatedSymbol)
                }
            }
            return true // continue iteration
        }
        logger.debug("Approach 1 result: Found \(macroOccurrenceCount) occurrences, \(foundSymbols.count) symbols")
        
        // Approach 2: Search for all class/struct definitions and check their source
        if foundSymbols.isEmpty {
            logger.debug("Approach 2: Scanning all struct/class definitions in index...")
            foundSymbols = try scanIndexForMacro(macroName: macroName)
            logger.debug("Approach 2 result: Found \(foundSymbols.count) symbols")
        }
        
        // Approach 3: Direct file system scan (most reliable for macros)
        if foundSymbols.isEmpty {
            logger.debug("Approach 3: Direct file system scan for @\(macroName)...")
            foundSymbols = try scanFilesForMacro(macroName: macroName)
            logger.debug("Approach 3 result: Found \(foundSymbols.count) symbols")
        }
        
        // Remove duplicates based on USR
        var seenUSRs = Set<String>()
        foundSymbols = foundSymbols.filter { symbol in
            if seenUSRs.contains(symbol.usr) {
                return false
            }
            seenUSRs.insert(symbol.usr)
            return true
        }
        
        return foundSymbols
    }
    
    // MARK: - Approach 2: Scan Index for Macro
    
    /// Scan all struct/class definitions and check their source for the macro
    /// - Parameter macroName: The macro name to search for
    /// - Returns: Array of symbols found with the macro
    private func scanIndexForMacro(macroName: String) throws -> [IndexedSymbol] {
        var symbols: [IndexedSymbol] = []
        
        // Get all symbols and check their source for the macro
        indexStore.forEachCanonicalSymbolOccurrence(
            containing: "",
            anchorStart: false,
            anchorEnd: false,
            subsequence: true,
            ignoreCase: false
        ) { [self] occurrence in
            let symbol = occurrence.symbol
            
            // Only interested in struct/class/enum definitions
            guard (symbol.kind == .struct || symbol.kind == .class || symbol.kind == .enum),
                  occurrence.roles.contains(.definition) else {
                return true
            }
            
            // Check if the source file contains the macro annotation for this symbol
            let filePath = occurrence.location.path
            if self.fileContainsMacroNearSymbol(
                filePath: filePath,
                symbolName: symbol.name,
                macroName: macroName,
                nearLine: occurrence.location.line
            ) {
                symbols.append(IndexedSymbol(
                    name: symbol.name,
                    usr: symbol.usr,
                    kind: symbol.kind,
                    filePath: filePath,
                    line: occurrence.location.line,
                    column: occurrence.location.utf8Column
                ))
            }
            
            return true
        }
        
        return symbols
    }
    
    /// Quick check if a source file contains a macro annotation near a symbol
    /// - Parameters:
    ///   - filePath: Path to the source file
    ///   - symbolName: Name of the symbol to check
    ///   - macroName: Name of the macro to search for
    ///   - nearLine: Line number where the symbol is defined
    /// - Returns: True if the macro is found near the symbol
    private func fileContainsMacroNearSymbol(
        filePath: String,
        symbolName: String,
        macroName: String,
        nearLine: Int
    ) -> Bool {
        guard let content = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            return false
        }
        
        let lines = content.components(separatedBy: .newlines)
        
        // Look a few lines before the symbol definition
        let searchStart = max(0, nearLine - 5)
        let searchEnd = min(lines.count, nearLine + 1)
        
        for i in searchStart..<searchEnd {
            let line = lines[i]
            if line.contains("@\(macroName)") {
                // Also verify the symbol name is nearby
                for j in i..<min(lines.count, i + 3) {
                    if lines[j].contains(symbolName) {
                        return true
                    }
                }
            }
        }
        
        return false
    }
    
    // MARK: - Approach 3: Direct File Scan
    
    /// Direct file system scan for macro annotations - most reliable method
    /// This doesn't rely on IndexStoreDB indexing the macro correctly
    /// - Parameter macroName: The macro name to search for
    /// - Returns: Array of symbols found with the macro
    private func scanFilesForMacro(macroName: String) throws -> [IndexedSymbol] {
        var symbols: [IndexedSymbol] = []
        let fileManager = FileManager.default
        
        logger.debug("  Scanning directory: \(sourceRoot)")
        
        // Find all .swift files in the source root
        guard let enumerator = fileManager.enumerator(
            at: URL(fileURLWithPath: sourceRoot),
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            logger.warning("  Could not enumerate directory: \(sourceRoot)")
            return symbols
        }
        
        var swiftFiles: [URL] = []
        for case let fileURL as URL in enumerator {
            if fileURL.pathExtension == "swift" {
                swiftFiles.append(fileURL)
            }
        }
        
        logger.debug("  Found \(swiftFiles.count) Swift files to scan")
        logger.debug("  Pattern: @\(macroName)(...)? followed by struct/class/enum")
        
        // Regex to find @MacroName (with optional parameters) followed by struct/class declaration
        // Matches: @MacroName or @MacroName("param") or @MacroName(arg1, arg2)
        let pattern = #"@\#(macroName)(\([^)]*\))?\s*\n?\s*(public\s+|private\s+|internal\s+|fileprivate\s+|open\s+)?(struct|class|enum)\s+(\w+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines, .dotMatchesLineSeparators]) else {
            logger.warning("  Failed to compile regex pattern")
            return symbols
        }
        
        var filesScanned = 0
        var totalMatches = 0
        
        for fileURL in swiftFiles {
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
                continue
            }
            
            filesScanned += 1
            
            // Quick check: does this file even contain the macro?
            if !content.contains("@\(macroName)") {
                continue
            }
            
            logger.debug("  Scanning file with @\(macroName): \(fileURL.lastPathComponent)")
            
            let range = NSRange(content.startIndex..<content.endIndex, in: content)
            let matches = regex.matches(in: content, options: [], range: range)
            
            totalMatches += matches.count
            if matches.count > 0 {
                logger.debug("    Found \(matches.count) matches in this file")
            }
            
            for match in matches {
                logger.debug("    Processing match with \(match.numberOfRanges) groups")
                
                // Group 0: full match
                // Group 1: optional parameters like ("test")
                // Group 2: optional access modifier
                // Group 3: struct/class/enum
                // Group 4: type name
                guard match.numberOfRanges >= 5 else {
                    logger.debug("      Skipping: not enough groups (\(match.numberOfRanges))")
                    continue
                }
                
                // Try to extract struct/class/enum (group 3)
                guard let kindRange = Range(match.range(at: 3), in: content) else {
                    logger.debug("      Skipping: could not extract kind range")
                    continue
                }
                let kind = String(content[kindRange])
                logger.debug("      Found kind: \(kind)")
                
                // Try to extract type name (group 4)
                guard let nameRange = Range(match.range(at: 4), in: content) else {
                    logger.debug("      Skipping: could not extract name range")
                    continue
                }
                let typeName = String(content[nameRange])
                logger.debug("      Found name: \(typeName)")
                
                // Calculate line number
                let matchStart = match.range.location
                let prefixContent = String(content.prefix(matchStart))
                let lineNumber = prefixContent.components(separatedBy: .newlines).count
                
                logger.debug("  Found @\(macroName) \(kind) \(typeName) at \(fileURL.path):\(lineNumber)")
                
                // Try to find this symbol in the index for USR
                if let indexedSymbol = symbolRepository.findSymbol(byName: typeName) {
                    symbols.append(indexedSymbol)
                    logger.debug("    -> Matched with indexed symbol (USR: \(indexedSymbol.usr.prefix(20))...)")
                } else {
                    // Create a symbol without USR from index
                    let symbol = IndexedSymbol(
                        name: typeName,
                        usr: "file://\(fileURL.path)#\(typeName)", // Synthetic USR
                        kind: kind == "struct" ? .struct : .class,
                        filePath: fileURL.path,
                        line: lineNumber,
                        column: 1
                    )
                    symbols.append(symbol)
                    logger.debug("    -> Created synthetic symbol (not found in index)")
                }
            }
        }
        
        logger.debug("  Scanned \(filesScanned) files, found \(totalMatches) total matches, extracted \(symbols.count) symbols")
        
        return symbols
    }
}
