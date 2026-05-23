---
id: quick-start
title: Quick Start
sidebar_label: Quick Start
sidebar_position: 3
---

# Quick Start

Get your first JSON Schema generated in under 5 minutes.

## 1. Create a Swift File with Model Annotations

Create a file called `MyModels.swift` in a directory of your choice:

```swift
import Foundation

// Mark a struct as a root model to generate JSON Schema
@Metadata(description: "A user account")
@RootModel(key: "user")
struct User {
    @Property(description: "Unique user ID")
    let id: String

    @Property(description: "Display name", minLength: 1, maxLength: 100)
    let name: String

    @Property(description: "Email address")
    let email: String

    @Property(description: "Account creation date")
    let createdAt: Date

    @Property(description: "Whether the account is active")
    let isActive: Bool
}

@Metadata(description: "A user's post")
@RootModel(key: "post")
struct Post {
    @Property(description: "Post ID")
    let id: String

    @Property(description: "Post title", minLength: 1)
    let title: String

    @Property(description: "Post body text")
    let body: String

    @Property(description: "Author user ID")
    let authorId: String

    @Property(description: "Tags associated with this post")
    let tags: [String]
}
```

## 2. Run Schemify

Point the CLI at the directory containing your Swift file:

```bash
schemify \
  --source-path ./MyModels \
  --output ./schema.json \
  --json-schema \
  --macro-only
```

**Flag breakdown:**

| Flag | Purpose |
|------|---------|
| `--source-path` | Directory containing your Swift source files |
| `--output` | Where to write the generated JSON Schema |
| `--json-schema` | Emit JSON Schema Draft 07 format |
| `--macro-only` | Only process files with `@RootModel` (faster) |

## 3. Inspect the Output

Open `schema.json` to see the generated schemas:

```json
[
  {
    "$schema": "http://json-schema.org/draft-07/schema#",
    "$id": "#user",
    "type": "object",
    "title": "User",
    "description": "A user account",
    "properties": {
      "id": {
        "type": "string",
        "description": "Unique user ID"
      },
      "name": {
        "type": "string",
        "description": "Display name",
        "minLength": 1,
        "maxLength": 100
      },
      "email": {
        "type": "string",
        "description": "Email address"
      },
      "createdAt": {
        "type": "string",
        "format": "date-time",
        "description": "Account creation date"
      },
      "isActive": {
        "type": "boolean",
        "description": "Whether the account is active"
      }
    },
    "required": ["id", "name", "email", "createdAt", "isActive"]
  },
  {
    "$schema": "http://json-schema.org/draft-07/schema#",
    "$id": "#post",
    "type": "object",
    "title": "Post",
    "description": "A user's post",
    "properties": {
      "id": { "type": "string", "description": "Post ID" },
      "title": { "type": "string", "description": "Post title", "minLength": 1 },
      "body": { "type": "string", "description": "Post body text" },
      "authorId": { "type": "string", "description": "Author user ID" },
      "tags": {
        "type": "array",
        "items": { "type": "string" },
        "description": "Tags associated with this post"
      }
    },
    "required": ["id", "title", "body", "authorId", "tags"]
  }
]
```

## 4. Generate Schema for a Single Type

If you only want a schema for one specific type:

```bash
schemify \
  --source-path ./MyModels \
  --symbol-name User \
  --output ./user-schema.json \
  --json-schema
```

## 5. Enable Verbose Output

For debugging or to understand what the tool is doing internally:

```bash
schemify \
  --source-path ./MyModels \
  --output ./schema.json \
  --json-schema \
  --verbose
```

You'll see per-file progress, discovered annotations, and property resolution details.

## Next Steps

Now that you've generated your first schema, explore more:

- **[Annotations Guide](guides/annotations)** — Learn all available annotation parameters
- **[CLI Usage](guides/cli-usage)** — Full reference for all command-line options
- **[Polymorphic Types](guides/polymorphic-types)** — Handle inheritance and `oneOf` schemas
- **[JSON Schema Output](guides/json-schema-output)** — Understand the generated schema format
- **[Examples](examples/ecommerce)** — See complete real-world usage
