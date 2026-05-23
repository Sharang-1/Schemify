import Foundation
import SwiftSyntax
import SwiftParser

/// Parser for extracting CodingKeys mappings from Swift types
class CodingKeysParser {
    private let fileCache: TwoTierFileCache?
    private let astCache: TwoTierASTCache?
    
    init(fileCache: TwoTierFileCache? = nil, astCache: TwoTierASTCache? = nil) {
        self.fileCache = fileCache
        self.astCache = astCache
    }
    
    /// Extract CodingKeys mappings from a type definition
    /// - Parameters:
    ///   - filePath: Absolute path to the source file
    ///   - typeName: Name of the type to extract CodingKeys from
    /// - Returns: Dictionary mapping property names to JSON keys (nil value means no string mapping)
    func extractCodingKeys(from filePath: String, typeName: String) -> [String: String?] {
        let sourceCode: String
        if let cache = fileCache {
            guard let content = try? cache.getContent(at: filePath) else { return [:] }
            sourceCode = content
        } else {
            guard let content = try? String(contentsOfFile: filePath, encoding: .utf8) else { return [:] }
            sourceCode = content
        }
        
        let sourceFile: SourceFileSyntax
        if let cache = astCache {
            sourceFile = cache.getOrParse(sourceCode, filePath: filePath)
        } else {
            sourceFile = Parser.parse(source: sourceCode)
        }
        
        let visitor = CodingKeysVisitor(targetTypeName: typeName)
        visitor.walk(sourceFile)
        
        return visitor.codingKeys
    }
    
    /// Static convenience for backward compatibility (no caching)
    static func extractCodingKeys(from filePath: String, typeName: String) -> [String: String?] {
        let parser = CodingKeysParser()
        return parser.extractCodingKeys(from: filePath, typeName: typeName)
    }
}
