import Foundation
import SwiftSyntax
import SwiftParser

/// Parser for @Property annotations
class PropertyParser {

    /// Extract all @Property annotations for properties in a type.
    /// Parses the file once and returns a dictionary keyed by property name.
    /// Only properties with @Property annotation will be included in the result.
    /// - Parameters:
    ///   - filePath: Absolute path to the source file
    ///   - typeName: The struct/class name to extract from
    /// - Returns: Dictionary of property name → PropertyAnnotation
    static func extractPropertyAnnotations(
        from filePath: String,
        typeName: String
    ) -> [String: PropertyAnnotation] {
        guard let sourceCode = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            return [:]
        }

        // Quick pre-check: skip files that don't mention the annotation
        guard sourceCode.contains("@Property") else {
            return [:]
        }

        let sourceFile = Parser.parse(source: sourceCode)
        let visitor = PropertyVisitor(targetTypeName: typeName)
        visitor.walk(sourceFile)
        return visitor.annotations
    }

    /// Extract the description from @Metadata(description:) on a type declaration.
    /// This is called from SymbolProcessor when building a ModelNode for an annotated type.
    /// - Parameters:
    ///   - filePath: Absolute path to the source file
    ///   - typeName: The struct/class name to look at
    /// - Returns: The description string, or nil if @Metadata is absent or has no description
    static func extractMetaDescription(
        from filePath: String,
        typeName: String
    ) -> String? {
        guard let sourceCode = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            return nil
        }

        // Quick pre-check: skip files that don't mention the annotation
        guard sourceCode.contains("@Metadata") else {
            return nil
        }

        let sourceFile = Parser.parse(source: sourceCode)
        let visitor = MetadataVisitor(targetTypeName: typeName)
        visitor.walk(sourceFile)
        return visitor.metaDescription
    }
}
