# Schemify

[![Build](https://github.com/Sharang-1/Schemify/actions/workflows/ci.yml/badge.svg)](https://github.com/Sharang-1/Schemify/actions)
[![Swift 5.9+](https://img.shields.io/badge/Swift-5.9+-orange.svg)](https://swift.org)
[![macOS 13+](https://img.shields.io/badge/macOS-13+-blue.svg)](https://developer.apple.com/macos/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Documentation](https://img.shields.io/badge/docs-sharang--1.github.io%2FSchemify-blue)](https://sharang-1.github.io/Schemify/)

A Swift command-line tool that generates JSON Schema from Swift models annotated with `@RootModel`.

📖 **[Full Documentation →](https://sharang-1.github.io/Schemify/)**

## Features

- **IndexStoreDB Integration**: Uses Xcode's index database to find symbols annotated with macros
- **SwiftSyntax Parsing**: Extracts property types including optionals (`Type?`), arrays (`[Type]`), and sets (`Set<Type>`)
- **Cycle Detection**: Prevents infinite loops from circular dependencies using USR-based tracking
- **JSON Output**: Generates a structured JSON representation of the model graph
- **Schema ID Support**: Extract custom schema IDs from `@RootModel(key: "...")` macro parameters
- **CodingKeys Mapping**: Parse `CodingKeys` enums for JSON property name mappings
- **Inheritance Tracking**: Track property sources across inheritance chains with proper attribution
- **Polymorphic Support**: Handle `@PolymorphicMapping` annotations for type discrimination
- **Protocol Conformance**: Detect polymorphic types through protocol conformance patterns
- **JSON Schema Format**: Generate JSON Schema Draft 2020-12 compliant output with custom structure

## Requirements

- macOS 13.0+
- Xcode 15.0+ (for IndexStoreDB compatibility)
- Swift 5.9+

## Installation

```bash
# Clone the repository
cd Schemify

# Build the project
swift build -c release

# The binary will be at .build/release/Schemify
```

## Usage

### Basic Usage

```bash
# Using automatic index detection (finds most recent DerivedData)
./Schemify --source-path /path/to/your/project/Sources

# Specifying the index path explicitly
./Schemify \
    --index-path ~/Library/Developer/Xcode/DerivedData/YourProject-abc123/Index.noindex/DataStore \
    --source-path /path/to/your/project/Sources

# Custom macro name (default is "RootModel")
./Schemify \
    --source-path /path/to/project \
    --macro-name MyCustomMacro

# Output to file
./Schemify \
    --source-path /path/to/project \
    --output graph.json

# Verbose logging
./Schemify \
    --source-path /path/to/project \
    --verbose
```

### Options

| Option | Short | Description |
|--------|-------|-------------|
| `--index-path` | `-i` | Path to IndexStoreDB (auto-detected if not provided) |
| `--source-path` | `-s` | Path to source files directory (required) |
| `--symbol-name` | | Name of the annotation to search for (default: RootModel) |
| `--macro-only` | | Force macro-only detection (skip protocol conformance search) |
| `--output` | `-o` | Output file path for JSON (default: schema.json) |
| `--verbose` | `-v` | Enable verbose logging |
| `--json-schema` | | Output in JSON Schema Draft 2020-12 format |

## How It Works

### Phase 1: Indexing
Uses IndexStoreDB to query Xcode's index for all symbols (structs/classes) that have references to the specified macro.

### Phase 2: Scanning
For each root symbol found, uses SwiftSyntax and a `SyntaxVisitor` to parse the source file and extract all property names and their types.

### Phase 3: Mapping
Filters out Swift primitive types (Int, String, Bool, etc.) and Foundation types. For custom types, recursively looks them up in the index and parses their properties.

### Phase 4: Output
Stores the relationships in a tree structure and outputs as JSON.

## Output Format

```json
{
  "generatedAt": "2024-01-15T10:30:00Z",
  "roots": [
    {
      "name": "User",
      "kind": "struct",
      "filePath": "/path/to/User.swift",
      "line": 10,
      "properties": [
        {
          "name": "id",
          "typeName": "String",
          "isOptional": false,
          "isArray": false,
          "isSet": false,
          "isDictionary": false
        },
        {
          "name": "address",
          "typeName": "Address",
          "isOptional": false,
          "isArray": false,
          "isSet": false,
          "isDictionary": false
        }
      ],
      "children": [
        {
          "name": "Address",
          "kind": "struct",
          "parentPropertyName": "address",
          "properties": [...],
          "children": [...],
          "isCyclic": false
        }
      ],
      "isCyclic": false
    }
  ]
}
```

## Handling Circular Dependencies

The tool detects circular dependencies using USR (Unified Symbol Resolution) tracking:

1. Before processing a symbol, its USR is added to a visited set
2. If a symbol's USR is already in the set, it's marked as `isCyclic: true`
3. Cyclic nodes have empty children arrays to break the infinite loop

Example with circular reference:
```swift
struct Category {
    let name: String
    let parentCategory: Category?  // Self-reference
}
```

Output:
```json
{
  "name": "Category",
  "children": [
    {
      "name": "Category",
      "parentPropertyName": "parentCategory",
      "isCyclic": true,
      "children": []
    }
  ]
}
```

## Troubleshooting

### Index Not Found
Make sure you've built your project in Xcode first. The index is created during compilation.

```bash
# Build your project to generate the index
xcodebuild -project YourProject.xcodeproj -scheme YourScheme build
```

### Macro Not Found
Ensure your project is using the macro correctly and it's been indexed by Xcode.

### libIndexStore.dylib Not Found
Make sure Xcode is installed and `xcode-select` points to a valid Xcode installation:

```bash
xcode-select -p
# Should output something like: /Applications/Xcode.app/Contents/Developer
```

## Example

See the `Examples/` directory for sample Swift models demonstrating various type relationships including:
- Simple properties (primitives)
- Optional types
- Arrays and Sets
- Nested custom types
- Self-referencing types (cycles)

## License

MIT License
