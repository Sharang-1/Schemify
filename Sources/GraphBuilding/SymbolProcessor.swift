import Foundation
import IndexStoreDB

/// Processes symbols and builds their node representations recursively
class SymbolProcessor {
    private let indexManager: IndexStoreManager
    private let sourceRoot: String
    private let parser: SwiftFileParser
    private let cycleDetector: CycleDetector
    private let logger: Logger
    private let fileCache: TwoTierFileCache?
    private let astCache: TwoTierASTCache?
    
    // Instance-based parsers with cache support
    private let codingKeysParser: CodingKeysParser
    private let polymorphicParser: PolymorphicParser
    
    /// Maximum depth for polymorphic expansion
    private let maxPolymorphicDepth = 10
        private let typeDeclarationPattern = #"(?:public\s+|private\s+|internal\s+|fileprivate\s+|open\s+)?(struct|class|enum|protocol)\s+(\w+)"#
    
    init(
        indexManager: IndexStoreManager,
        sourceRoot: String,
        parser: SwiftFileParser,
        cycleDetector: CycleDetector,
        logger: Logger,
        fileCache: TwoTierFileCache? = nil,
        astCache: TwoTierASTCache? = nil
    ) {
        self.indexManager = indexManager
        self.sourceRoot = sourceRoot
        self.parser = parser
        self.cycleDetector = cycleDetector
        self.logger = logger
        self.fileCache = fileCache
        self.astCache = astCache
        self.codingKeysParser = CodingKeysParser(fileCache: fileCache, astCache: astCache)
        self.polymorphicParser = PolymorphicParser(fileCache: fileCache, astCache: astCache)
    }
    
    /// Process a single symbol and recursively build its child graph
    /// - Parameters:
    ///   - symbol: The symbol to process
    ///   - schemaId: Optional schema ID from @RootModel parameter
    ///   - depth: Current recursion depth (for logging)
    ///   - isPolymorphic: Whether this is a polymorphic variant
    ///   - polymorphicDepth: Current polymorphic expansion depth
    /// - Returns: A ModelNode representing the symbol and its children
    func processSymbol(
        _ symbol: IndexedSymbol,
        schemaId: String? = nil,
        depth: Int,
        isPolymorphic: Bool = false,
        polymorphicDepth: Int = 0
    ) throws -> ModelNode? {
        let indent = String(repeating: "  ", count: depth)
        logger.debug("\(indent)Processing: \(symbol.name) (USR: \(symbol.usr.prefix(20))...)")
        
        // Check polymorphic depth limit
        if polymorphicDepth > maxPolymorphicDepth {
            logger.warning("\(indent)⚠️ Max polymorphic depth reached for \(symbol.name)")
            return nil
        }
        
        // RECURSION GUARD: Check if we've already visited this symbol in current path
        if cycleDetector.isVisited(symbol.usr) {
            logger.debug("\(indent)⚠️ Cycle detected for \(symbol.name) - skipping")
            return cycleDetector.createCyclicNode(
                for: symbol,
                schemaId: schemaId,
                isPolymorphic: isPolymorphic
            )
        }
        
        // Check cache - if found, mark as cyclic since we're visiting again
        if let cached = cycleDetector.getCachedNode(for: symbol.usr) {
            logger.debug("\(indent)⚠️ Cycle detected for \(symbol.name) (from cache) - skipping")
            return cycleDetector.createCyclicNodeFromCache(cached, schemaId: schemaId)
        }
        
        // Mark as visited BEFORE processing children
        cycleDetector.markVisited(symbol.usr)
        
        // Early release: mark file as actively processing
        fileCache?.beginProcessing(filePath: symbol.filePath)
        astCache?.beginProcessing(filePath: symbol.filePath)
        defer {
            fileCache?.endProcessing(filePath: symbol.filePath)
            astCache?.endProcessing(filePath: symbol.filePath)
        }
        
        // Get inheritance information
        let inheritanceChain = indexManager.getInheritanceChain(of: symbol.name, inFile: symbol.filePath)
        let inheritsFrom = inheritanceChain.first?.name
        
        if let parent = inheritsFrom {
            logger.debug("\(indent)  Inherits from: \(parent)")
        }
        
        // Collect inherited properties
        let inheritedProperties = try collectInheritedProperties(
            from: inheritanceChain,
            indent: indent
        )
        
        // Extract properties and enum cases using SwiftSyntax
        let properties: [ExtractedProperty]
        let enumCases: [EnumCaseInfo]
        do {
            let result = try parser.extractProperties(
                fromFile: symbol.filePath,
                typeName: symbol.name
            )
            properties = result.properties
            enumCases = result.enumCases
        } catch {
            logger.warning("\(indent)Failed to parse \(symbol.name): \(error.localizedDescription)")
            return nil
        }
        
        logger.debug("\(indent)Found \(properties.count) properties and \(enumCases.count) enum cases in \(symbol.name)")
        
        // Extract CodingKeys for this type
        let codingKeys = codingKeysParser.extractCodingKeys(from: symbol.filePath, typeName: symbol.name)

        // Extract @Metadata description only for root schemas (types with @RootModel).
        // Nested types and polymorphic variants are never root schemas, so @Metadata
        // on them has no effect on the output.
        let schemaDescription: String?
        if schemaId != nil {
            schemaDescription = PropertyParser.extractMetaDescription(
                from: symbol.filePath,
                typeName: symbol.name
            )
        } else {
            schemaDescription = nil
        }

        // Batch-extract @Property annotations for all properties (one file parse)
        let propertyAnnotations = PropertyParser.extractPropertyAnnotations(
            from: symbol.filePath,
            typeName: symbol.name
        )

        // Process properties and find children
        let (propertyInfos, children) = try processProperties(
            properties,
            for: symbol,
            codingKeys: codingKeys,
            propertyAnnotations: propertyAnnotations,
            depth: depth,
            polymorphicDepth: polymorphicDepth,
            indent: indent
        )
        
        let kindString: String
        switch symbol.kind {
        case .struct:
            kindString = "struct"
        case .class:
            kindString = "class"
        case .enum:
            kindString = "enum"
        default:
            kindString = "unknown"
        }
        
        let node = ModelNode(
            name: symbol.name,
            kind: kindString,
            filePath: symbol.filePath,
            line: symbol.line,
            schemaId: schemaId,
            schemaDescription: schemaDescription,
            inheritsFrom: inheritsFrom,
            inheritedProperties: inheritedProperties,
            properties: propertyInfos,
            enumCases: enumCases,
            children: children,
            isCyclic: false,
            isPolymorphic: isPolymorphic
        )
        
        // Cache the result
        cycleDetector.cacheNode(node, for: symbol.usr)
        
        return node
    }
    
    // MARK: - Private Helpers
    
    /// Collect inherited properties from parent classes/structs
    private func collectInheritedProperties(
        from inheritanceChain: [IndexedSymbol],
        indent: String
    ) throws -> [InheritedPropertyInfo] {
        var inheritedProperties: [InheritedPropertyInfo] = []
        
        for parentSymbol in inheritanceChain {
            do {
                let parentResult = try parser.extractProperties(
                    fromFile: parentSymbol.filePath,
                    typeName: parentSymbol.name
                )
                
                // Find original declaration for each property
                for property in parentResult.properties {
                    var originalSymbol = parentSymbol
                    let declaredIn = parentSymbol.name
                    
                    // Walk up the chain to find original declaration
                    let parentChain = indexManager.getInheritanceChain(of: parentSymbol.name, inFile: parentSymbol.filePath)
                    for ancestor in parentChain.reversed() {
                        if let ancestorResult = try? parser.extractProperties(fromFile: ancestor.filePath, typeName: ancestor.name),
                           ancestorResult.properties.contains(where: { $0.name == property.name }) {
                            originalSymbol = ancestor
                        }
                    }
                    
                    // Extract CodingKeys for this property
                    let codingKeys = codingKeysParser.extractCodingKeys(from: parentSymbol.filePath, typeName: parentSymbol.name)
                    let codingKey = codingKeys[property.name] ?? nil
                    
                    inheritedProperties.append(InheritedPropertyInfo(
                        name: property.name,
                        typeName: property.typeName,
                        isOptional: property.isOptional,
                        isArray: property.isArray,
                        isSet: property.isSet,
                        isDictionary: property.isDictionary,
                        codingKey: codingKey,
                        declaredIn: declaredIn,
                        originallyDeclaredIn: originalSymbol.name,
                        filePath: originalSymbol.filePath,
                        line: originalSymbol.line
                    ))
                }
            } catch {
                logger.warning("\(indent)  Failed to extract properties from parent \(parentSymbol.name)")
            }
        }
        
        return inheritedProperties
    }
    
    /// Process properties and build children nodes
    private func processProperties(
        _ properties: [ExtractedProperty],
        for symbol: IndexedSymbol,
        codingKeys: [String: String?],
        propertyAnnotations: [String: PropertyAnnotation] = [:],
        depth: Int,
        polymorphicDepth: Int,
        indent: String
    ) throws -> (propertyInfos: [PropertyInfo], children: [ModelNode]) {
        var propertyInfos: [PropertyInfo] = []
        var children: [ModelNode] = []
        
        for property in properties {
            // Check for @PolymorphicMapping on this property
            let polymorphicInfo = polymorphicParser.extractPolymorphicMapping(
                from: symbol.filePath,
                typeName: symbol.name,
                propertyName: property.name
            )
            
            if let polyInfo = polymorphicInfo {
                logger.debug("\(indent)  🔄 Found @PolymorphicMapping on \(property.name): discriminator=\(polyInfo.discriminatorKey), variants=\(polyInfo.variants.keys.joined(separator: ", "))")
            }
            
            // Get CodingKey for this property
            let codingKey = codingKeys[property.name] ?? nil
            
            var propertyInfo = PropertyInfo(
                name: property.name,
                typeName: property.typeName,
                isOptional: property.isOptional,
                isArray: property.isArray,
                isSet: property.isSet,
                isDictionary: property.isDictionary,
                dictionaryKeyType: property.genericTypes.first,
                codingKey: codingKey
            )
            
            // Check if this property is polymorphic or if type should be explored
            if let polyInfo = polymorphicInfo {
                let variants = try processPolymorphicVariants(
                    polyInfo,
                    parentSymbol: symbol,
                    depth: depth,
                    polymorphicDepth: polymorphicDepth,
                    indent: indent
                )
                
                // Add polymorphism info to the property
                propertyInfo.isPolymorphic = true
                propertyInfo.polymorphism = PolymorphicInfo(
                    discriminatorKey: polyInfo.discriminatorKey,
                    variants: variants,
                    isProtocol: polyInfo.isProtocol
                )
            }
            
            // Apply @Property annotation data (if present)
            if let annotation = propertyAnnotations[property.name] {
                // key parameter overrides CodingKeys enum mapping
                if let key = annotation.key {
                    propertyInfo.codingKey = key
                }
                if !annotation.description.isEmpty {
                    propertyInfo.description = annotation.description
                }
                if annotation.isDeprecated {
                    propertyInfo.isDeprecated = true
                }
                if !annotation.regexPatterns.isEmpty {
                    propertyInfo.regexPatterns = annotation.regexPatterns
                }
                // Sentinel: -0.0 (negative zero) means "not provided"
                if !(annotation.min.sign == .minus && annotation.min.isZero) {
                    propertyInfo.minimum = annotation.min
                }
                if !(annotation.max.sign == .minus && annotation.max.isZero) {
                    propertyInfo.maximum = annotation.max
                }
            }

            propertyInfos.append(propertyInfo)
            
            // Explore non-polymorphic types as children
            if polymorphicInfo == nil && shouldExploreType(property.typeName) {
                logger.debug("\(indent)  Property \(property.name): \(property.typeName) - exploring...")
                
                if let childNodes = try explorePropertyType(
                    property,
                    parentSymbol: symbol,
                    depth: depth,
                    polymorphicDepth: polymorphicDepth,
                    indent: indent
                ) {
                    children.append(contentsOf: childNodes)
                }
            } else {
                logger.debug("\(indent)  Property \(property.name): \(property.typeName) - primitive/ignored")
            }
        }
        
        return (propertyInfos, children)
    }
    
    /// Process polymorphic variants for a property
    private func processPolymorphicVariants(
        _ polyInfo: PolymorphicParser.ParsedPolymorphicMapping,
        parentSymbol: IndexedSymbol,
        depth: Int,
        polymorphicDepth: Int,
        indent: String
    ) throws -> [PolymorphicVariant] {
        var variants: [PolymorphicVariant] = []
        
        for (discriminatorValue, variantTypeName) in polyInfo.variants {
            logger.debug("\(indent)    Expanding variant: \(discriminatorValue) -> \(variantTypeName)")
            
            // Find the variant type
            let variantSymbol = findSymbolByNameWithFallback(variantTypeName, preferredFilePath: parentSymbol.filePath)
            
            if let variantSymbol = variantSymbol {
                if let variantNode = try processSymbol(
                    variantSymbol,
                    depth: depth + 1,
                    isPolymorphic: true,
                    polymorphicDepth: polymorphicDepth + 1
                ) {
                    let variant = PolymorphicVariant(
                        discriminatorValue: discriminatorValue,
                        typeName: variantTypeName,
                        schema: variantNode
                    )
                    variants.append(variant)
                }
            } else {
                logger.warning("\(indent)    Could not find variant type: \(variantTypeName)")
            }
        }
        
        return variants
    }
    
    /// Explore a property's type and return child nodes
    private func explorePropertyType(
        _ property: ExtractedProperty,
        parentSymbol: IndexedSymbol,
        depth: Int,
        polymorphicDepth: Int,
        indent: String
    ) throws -> [ModelNode]? {
        // Try index lookup first, then fallback to source-based lookup in the same file.
        let childSymbol = findSymbolByNameWithFallback(property.typeName, preferredFilePath: parentSymbol.filePath)
        
        guard let childSymbol = childSymbol else {
            logger.debug("\(indent)  Could not find \(property.typeName) in index")
            return nil
        }
        
        // Check if this type is actually a protocol - if so, find all conforming types
        if childSymbol.kind == .protocol {
            return try handleProtocolType(
                property,
                protocolSymbol: childSymbol,
                depth: depth,
                polymorphicDepth: polymorphicDepth,
                indent: indent
            )
        } else {
            // Regular type exploration
            if let childNode = try processSymbol(childSymbol, depth: depth + 1, polymorphicDepth: polymorphicDepth) {
                // Associate the child with its parent property
                var nodeWithProperty = childNode
                nodeWithProperty.parentPropertyName = property.name
                return [nodeWithProperty]
            }
        }
        
        return nil
    }
    
    /// Handle exploration of protocol types
    private func handleProtocolType(
        _ property: ExtractedProperty,
        protocolSymbol: IndexedSymbol,
        depth: Int,
        polymorphicDepth: Int,
        indent: String
    ) throws -> [ModelNode]? {
        logger.debug("\(indent)    \(property.typeName) is a protocol - finding all conforming types")
        let conformingTypes = indexManager.findTypesConforming(to: property.typeName)
        
        // Build polymorphic variants for protocol conformance
        var variants: [PolymorphicVariant] = []
        for conformingType in conformingTypes {
            logger.debug("\(indent)      Conforming type: \(conformingType.name)")
            if let conformingNode = try processSymbol(
                conformingType,
                depth: depth + 1,
                isPolymorphic: true,
                polymorphicDepth: polymorphicDepth + 1
            ) {
                let variant = PolymorphicVariant(
                    discriminatorValue: conformingType.name,
                    typeName: conformingType.name,
                    schema: conformingNode
                )
                variants.append(variant)
            }
        }
        
        // Update would need to happen in processProperties, not here
        // Return empty for now as this is handled differently
        return nil
    }
    
    /// Determine if a type should be explored (i.e., it's not a primitive)
    private func shouldExploreType(_ typeName: String) -> Bool {
        // Skip primitives
        if TypeUtilities.isPrimitiveType(typeName) {
            return false
        }
        
        // Skip known framework types that aren't models
        let frameworkTypes: Set<String> = [
            "View", "Color", "Image", "Text", "Font",
            "Binding", "State", "Published", "ObservableObject",
            "Error", "Result", "Codable", "Hashable", "Equatable",
            "Identifiable", "Comparable"
        ]
        
        if frameworkTypes.contains(typeName) {
            return false
        }
        
        // Skip generic placeholders (single letter types like T, U, V)
        if typeName.count == 1 && typeName.first?.isUppercase == true {
            return false
        }
        
        return true
    }

    /// Find a symbol by name using IndexStore first and then source-file fallback for local declarations.
    private func findSymbolByNameWithFallback(_ typeName: String, preferredFilePath: String) -> IndexedSymbol? {
        if let symbol = indexManager.findSymbolByName(typeName, inFile: preferredFilePath) {
            return symbol
        }

        if let symbol = indexManager.findSymbolByName(typeName) {
            return symbol
        }

        return findTypeDeclarationInFile(typeName: typeName, filePath: preferredFilePath)
    }

    /// Parse a file to find a local type declaration and create a synthetic symbol when IndexStore is missing it.
    private func findTypeDeclarationInFile(typeName: String, filePath: String) -> IndexedSymbol? {
        guard let source = try? String(contentsOfFile: filePath, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: typeDeclarationPattern) else {
            return nil
        }

        let lines = source.components(separatedBy: .newlines)
        for (index, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = regex.firstMatch(in: line, range: range),
                  match.numberOfRanges >= 3,
                  let kindRange = Range(match.range(at: 1), in: line),
                  let nameRange = Range(match.range(at: 2), in: line) else {
                continue
            }

            let foundName = String(line[nameRange])
            guard foundName == typeName else {
                continue
            }

            let kindText = String(line[kindRange])
            let symbolKind: IndexSymbolKind
            switch kindText {
            case "struct":
                symbolKind = .struct
            case "class":
                symbolKind = .class
            case "enum":
                symbolKind = .enum
            case "protocol":
                symbolKind = .protocol
            default:
                continue
            }

            logger.debug("  Using source fallback for type \(typeName) in \(filePath)")
            return IndexedSymbol(
                name: typeName,
                usr: "file://\(filePath)#\(typeName)",
                kind: symbolKind,
                filePath: filePath,
                line: index + 1,
                column: 1
            )
        }

        return nil
    }
}
