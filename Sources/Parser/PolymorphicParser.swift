import Foundation
import SwiftSyntax
import SwiftParser

/// Result of parsing @PolymorphicMapping annotation
struct PolymorphicMapping {
    let discriminatorKey: String
    let variants: [String: String]  // discriminator value -> type name
}

/// Parser for extracting @PolymorphicMapping annotation information
class PolymorphicParser {
    
    /// Internal result type for parsing (before schema expansion)
    struct ParsedPolymorphicMapping {
        let discriminatorKey: String
        let variants: [String: String]  // discriminator value -> type name
        let isProtocol: Bool
    }
    
    private let fileCache: TwoTierFileCache?
    private let astCache: TwoTierASTCache?
    
    init(fileCache: TwoTierFileCache? = nil, astCache: TwoTierASTCache? = nil) {
        self.fileCache = fileCache
        self.astCache = astCache
    }
    
    /// Extract @PolymorphicMapping annotation from a property
    /// - Parameters:
    ///   - filePath: Absolute path to the source file
    ///   - typeName: Name of the type containing the property
    ///   - propertyName: Name of the property to check
    /// - Returns: ParsedPolymorphicMapping if found, nil otherwise
    func extractPolymorphicMapping(
        from filePath: String,
        typeName: String,
        propertyName: String
    ) -> ParsedPolymorphicMapping? {
        let sourceCode: String
        if let cache = fileCache {
            guard let content = try? cache.getContent(at: filePath) else { return nil }
            sourceCode = content
        } else {
            guard let content = try? String(contentsOfFile: filePath, encoding: .utf8) else { return nil }
            sourceCode = content
        }
        
        let sourceFile: SourceFileSyntax
        if let cache = astCache {
            sourceFile = cache.getOrParse(sourceCode, filePath: filePath)
        } else {
            sourceFile = Parser.parse(source: sourceCode)
        }
        
        let visitor = PolymorphicVisitor(targetTypeName: typeName, targetPropertyName: propertyName)
        visitor.walk(sourceFile)
        
        if let mapping = visitor.polymorphicMapping {
            return ParsedPolymorphicMapping(
                discriminatorKey: mapping.discriminatorKey,
                variants: mapping.variants,
                isProtocol: false
            )
        }
        
        return nil
    }
    
    /// Static convenience for backward compatibility (no caching)
    static func extractPolymorphicMapping(
        from filePath: String,
        typeName: String,
        propertyName: String
    ) -> ParsedPolymorphicMapping? {
        let parser = PolymorphicParser()
        return parser.extractPolymorphicMapping(from: filePath, typeName: typeName, propertyName: propertyName)
    }
    
    /// Extract polymorphic mapping using regex (fallback)
    /// Pattern: @PolymorphicMapping(discriminator: "type", variants: ["dog": Dog.self, "cat": Cat.self])
    func extractPolymorphicMappingRegex(
        from filePath: String,
        propertyName: String
    ) -> ParsedPolymorphicMapping? {
        let content: String
        if let cache = fileCache {
            guard let c = try? cache.getContent(at: filePath) else { return nil }
            content = c
        } else {
            guard let c = try? String(contentsOfFile: filePath, encoding: .utf8) else { return nil }
            content = c
        }
        
        let lines = content.components(separatedBy: .newlines)
        
        for (index, line) in lines.enumerated() {
            if line.contains("@PolymorphicMapping") {
                let nextLines = lines.dropFirst(index + 1).prefix(3).joined(separator: " ")
                if nextLines.contains("\\b\(propertyName)\\b") {
                    if let mapping = Self.parsePolymorphicAnnotation(line) {
                        return ParsedPolymorphicMapping(
                            discriminatorKey: mapping.discriminatorKey,
                            variants: mapping.variants,
                            isProtocol: false
                        )
                    }
                }
            }
        }
        
        return nil
    }
    
    /// Static convenience for regex fallback (backward compatibility)
    static func extractPolymorphicMappingRegex(
        from filePath: String,
        propertyName: String
    ) -> ParsedPolymorphicMapping? {
        let parser = PolymorphicParser()
        return parser.extractPolymorphicMappingRegex(from: filePath, propertyName: propertyName)
    }
    
    // MARK: - Helper Methods
    
    /// Parse @PolymorphicMapping annotation string
    private static func parsePolymorphicAnnotation(_ annotation: String) -> ParsedPolymorphicMapping? {
        // Extract discriminator key
        let discriminatorPattern = #"discriminator:\s*"([^"]*)""#
        guard let discriminatorRegex = try? NSRegularExpression(pattern: discriminatorPattern),
              let discriminatorMatch = discriminatorRegex.firstMatch(
                in: annotation,
                range: NSRange(annotation.startIndex..<annotation.endIndex, in: annotation)
              ),
              let discriminatorRange = Range(discriminatorMatch.range(at: 1), in: annotation) else {
            return nil
        }
        
        let discriminatorKey = String(annotation[discriminatorRange])
        
        // Extract variants
        let variantsPattern = #"variants:\s*\[([^\]]*)\]"#
        guard let variantsRegex = try? NSRegularExpression(pattern: variantsPattern),
              let variantsMatch = variantsRegex.firstMatch(
                in: annotation,
                range: NSRange(annotation.startIndex..<annotation.endIndex, in: annotation)
              ),
              let variantsRange = Range(variantsMatch.range(at: 1), in: annotation) else {
            return ParsedPolymorphicMapping(discriminatorKey: discriminatorKey, variants: [:], isProtocol: false)
        }
        
        let variantsString = String(annotation[variantsRange])
        let variants = parseVariants(variantsString)
        
        return ParsedPolymorphicMapping(discriminatorKey: discriminatorKey, variants: variants, isProtocol: false)
    }
    
    /// Parse variants string like "dog": Dog.self, "cat": Cat.self
    private static func parseVariants(_ variantsString: String) -> [String: String] {
        var variants: [String: String] = [:]
        
        // Pattern: "value": Type.self
        let pattern = #""([^"]*)"\s*:\s*(\w+)\.self"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return variants
        }
        
        let matches = regex.matches(
            in: variantsString,
            range: NSRange(variantsString.startIndex..<variantsString.endIndex, in: variantsString)
        )
        
        for match in matches {
            guard match.numberOfRanges >= 3,
                  let keyRange = Range(match.range(at: 1), in: variantsString),
                  let typeRange = Range(match.range(at: 2), in: variantsString) else {
                continue
            }
            
            let key = String(variantsString[keyRange])
            let typeName = String(variantsString[typeRange])
            variants[key] = typeName
        }
        
        return variants
    }
}
