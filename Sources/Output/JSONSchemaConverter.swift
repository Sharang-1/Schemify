import Foundation

/// Converts ModelGraph to JSON Schema format
/// https://json-schema.org/
class JSONSchemaConverter {
    
    /// Convert a ModelGraph to JSON Schema format
    /// Returns a JSON string containing array of schema objects
    static func convert(_ graph: ModelGraph, baseURL: String = "https://example.com/schemas") -> String {
        var schemasArray: [[String: Any]] = []
        
        // Build a lookup map of all nodes in the graph for inlining
        // Priority: Root nodes with schemaId should not be overwritten by children
        var nodeMap: [String: ModelNode] = [:]
        
        // First, add all children (they might not have schemaId)
        for root in graph.roots {
            addChildrenToMap(root, map: &nodeMap)
        }
        
        // Then, add/overwrite with roots (they have schemaId and take priority)
        for root in graph.roots {
            nodeMap[root.name] = root
        }
        
        // Track seen schema IDs to detect duplicates
        var schemaIdToFile: [String: String] = [:]
        
        // Convert each root schema
        for root in graph.roots {
            // Check for duplicate schema IDs
            if let schemaId = root.schemaId {
                if let existingFile = schemaIdToFile[schemaId] {
                    // Found a duplicate - fail with error
                    let error = """
                    ❌ ERROR: Duplicate schema ID detected!
                    
                    Schema ID: '\(schemaId)'
                    First defined in:  \(existingFile)
                    Also defined in:   \(root.filePath)
                    
                    Each @RootModel(key: "...") must have a unique key.
                    Please use different schema IDs or remove one of the duplicate annotations.
                    """
                    print(error)
                    fatalError("Duplicate schema ID '\(schemaId)' found in multiple files")
                }
                schemaIdToFile[schemaId] = root.filePath
            }
            
            let schema = convertNodeInline(root, nodeMap: nodeMap)
            
            // Build metadata — description from @Metadata(description:) if present
            let metaData: [String: Any] = [
                "description": root.schemaDescription ?? ""
            ]
            
            // Build the structured schema object
            let schemaObject: [String: Any] = [
                "schemaDefinition": schema,
                "status": "APPROVED",
                "associatedKeys": [], // Can be populated with related schema IDs
                "metaData": metaData
            ]
            
            schemasArray.append(schemaObject)
        }
        
        // Convert to JSON string
        if let jsonData = try? JSONSerialization.data(withJSONObject: schemasArray, options: [.prettyPrinted, .sortedKeys]),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            return jsonString
        }
        
        return "[]"
    }
    
    /// Recursively add all children to the node map
    private static func addChildrenToMap(_ node: ModelNode, map: inout [String: ModelNode]) {
        for child in node.children {
            map[child.name] = child
            addChildrenToMap(child, map: &map)
        }
    }
    
    /// Convert a ModelNode to a JSON Schema object (inline, no definitions)
    private static func convertNodeInline(_ node: ModelNode, nodeMap: [String: ModelNode], isNested: Bool = false) -> [String: Any] {
        var schema: [String: Any] = [
            "type": "object"
        ]
        
        // Add $schema and $id only for root schemas (not nested)
        if !isNested {
            schema["$schema"] = "http://json-schema.org/draft-07/schema#"
            if let schemaId = node.schemaId {
                schema["$id"] = "#\(schemaId)"
            }
        } else {
            // For nested objects, add $id if available
            if let schemaId = node.schemaId {
                schema["$id"] = "#\(schemaId)"
            }
        }
        
        // Handle enum cases
        if !node.enumCases.isEmpty {
            schema["type"] = "string"
            schema["enum"] = node.enumCases.map { $0.name }
            return schema
        }
        
        // Add properties
        if !node.properties.isEmpty {
            schema["properties"] = convertPropertiesInline(node.properties, nodeMap: nodeMap)
            
            let required = node.properties.filter { !$0.isOptional }.map { 
                $0.codingKey ?? $0.name 
            }
            if !required.isEmpty {
                schema["required"] = required
            }
        }
        
        return schema
    }
    
    /// Convert properties to JSON Schema properties object (inline)
    private static func convertPropertiesInline(_ properties: [PropertyInfo], nodeMap: [String: ModelNode]) -> [String: Any] {
        var propertiesSchema: [String: Any] = [:]
        
        for property in properties {
            let propertyName = property.codingKey ?? property.name
            
            if property.isPolymorphic, let polymorphism = property.polymorphism {
                // Handle polymorphism with oneOf (inline)
                propertiesSchema[propertyName] = convertPolymorphicPropertyInline(property, polymorphism: polymorphism, nodeMap: nodeMap)
            } else {
                propertiesSchema[propertyName] = convertPropertyTypeInline(property, nodeMap: nodeMap)
            }
        }
        
        return propertiesSchema
    }
    
    /// Convert a polymorphic property to JSON Schema with oneOf (inline)
    private static func convertPolymorphicPropertyInline(_ property: PropertyInfo, polymorphism: PolymorphicInfo, nodeMap: [String: ModelNode]) -> [String: Any] {
        var schemas: [[String: Any]] = []
        
        for variant in polymorphism.variants {
            // Create inline variant schema with discriminator
            var variantSchema: [String: Any] = [
                "type": "object"
            ]
            
            // Get properties from the variant schema
            // Always use "type" as the discriminator field name (not the custom key)
            var properties: [String: Any] = [
                "type": [
                    "const": variant.discriminatorValue
                ]
            ]
            
            // Add variant type properties inline
            let variantNode = variant.schema
            for prop in variantNode.properties {
                let propName = prop.codingKey ?? prop.name
                // Skip the "type" property if it already exists in the variant schema
                if propName == "type" {
                    continue
                }
                properties[propName] = convertPropertyTypeInline(prop, nodeMap: nodeMap)
            }
            
            variantSchema["properties"] = properties
            
            // Build required array - always include "type" first
            var required = ["type"]
            required.append(contentsOf: variantNode.properties.filter { 
                !$0.isOptional && ($0.codingKey ?? $0.name) != "type" 
            }.map { $0.codingKey ?? $0.name })
            
            if !required.isEmpty {
                variantSchema["required"] = required
            }
            
            // Add title if available
            variantSchema["title"] = variant.typeName
            
            schemas.append(variantSchema)
        }
        
        return [
            "type": "object",
            "oneOf": schemas
        ]
    }
    
    /// Convert a property type to JSON Schema type (inline)
    private static func convertPropertyTypeInline(_ property: PropertyInfo, nodeMap: [String: ModelNode]) -> [String: Any] {
        // Build the base schema for the property's type
        var propertySchema: [String: Any]

        if property.isArray {
            // Handle arrays
            if let childNode = nodeMap[property.typeName] {
                propertySchema = ["type": "array", "items": convertNodeInline(childNode, nodeMap: nodeMap, isNested: true)]
            } else {
                propertySchema = ["type": "array", "items": typeSchemaInline(property.typeName)]
            }
        } else if property.isSet {
            // Handle sets (as arrays with uniqueItems)
            if let childNode = nodeMap[property.typeName] {
                propertySchema = ["type": "array", "items": convertNodeInline(childNode, nodeMap: nodeMap, isNested: true), "uniqueItems": true]
            } else {
                propertySchema = ["type": "array", "items": typeSchemaInline(property.typeName), "uniqueItems": true]
            }
        } else if property.isDictionary {
            // Handle dictionaries (as objects with additionalProperties)
            if let childNode = nodeMap[property.typeName] {
                propertySchema = ["type": "object", "additionalProperties": convertNodeInline(childNode, nodeMap: nodeMap, isNested: true)]
            } else {
                propertySchema = ["type": "object", "additionalProperties": typeSchemaInline(property.typeName)]
            }
            if let keyType = property.dictionaryKeyType, keyType == "Bool" {
                propertySchema["propertyNames"] = ["pattern": "^(true|false)$"]
            }
        } else if let childNode = nodeMap[property.typeName] {
            // Nested object type
            propertySchema = convertNodeInline(childNode, nodeMap: nodeMap, isNested: true)
        } else {
            // Regular primitive type
            propertySchema = typeSchemaInline(property.typeName)
        }

        // Apply @Property annotation overlays (JSON Schema Draft 7 keywords only)

        // description — supported by all types
        if let desc = property.description, !desc.isEmpty {
            propertySchema["description"] = desc
        }

        // regex patterns — single: "pattern", multiple: "allOf" with multiple pattern schemas
        if let patterns = property.regexPatterns, !patterns.isEmpty {
            if patterns.count == 1 {
                propertySchema["pattern"] = patterns[0]
            } else {
                propertySchema["allOf"] = patterns.map { ["pattern": $0] as [String: Any] }
            }
        }

        // minimum / maximum — only for numeric Swift types
        let numericTypes: Set<String> = [
            "Int", "Int8", "Int16", "Int32", "Int64",
            "UInt", "UInt8", "UInt16", "UInt32", "UInt64",
            "Float", "Double", "Decimal", "CGFloat"
        ]
        if numericTypes.contains(property.typeName) {
            if let min = property.minimum {
                propertySchema["minimum"] = min
            }
            if let max = property.maximum {
                propertySchema["maximum"] = max
            }
        }

        return propertySchema
    }
    
    /// Get JSON Schema type for a Swift type (inline, no $ref)
    private static func typeSchemaInline(_ typeName: String) -> [String: Any] {
        switch typeName {
        case "String":
            return ["type": "string"]
        case "Int", "Int8", "Int16", "Int32", "Int64",
             "UInt", "UInt8", "UInt16", "UInt32", "UInt64":
            return ["type": "integer"]
        case "Float", "Double", "Decimal", "CGFloat":
            return ["type": "number"]
        case "Bool":
            return ["type": "boolean"]
        case "Date":
            return ["type": "string", "format": "date-time"]
        case "URL":
            return ["type": "string", "format": "uri"]
        case "UUID":
            return ["type": "string", "format": "uuid"]
        case "Data":
            return ["type": "string", "format": "byte"]
        default:
            // Non-primitive type that we couldn't resolve - mark as object
            return ["type": "object"]
        }
    }
}
