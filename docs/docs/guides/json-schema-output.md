---
id: json-schema-output
title: JSON Schema Output Format
sidebar_label: JSON Schema Output
sidebar_position: 4
---

# JSON Schema Output Format

Schemify generates [JSON Schema Draft 07](https://json-schema.org/specification-links#draft-7) compatible output. This page describes the structure of the emitted schemas.

## Top-Level Structure

The output is always a JSON **array** of schema objects, even when only one model is discovered:

```json
[
  { "$schema": "...", "$id": "#model-one", ... },
  { "$schema": "...", "$id": "#model-two", ... }
]
```

## Schema Object Structure

Each schema object follows this structure:

```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "$id": "#<key>",
  "type": "object",
  "title": "<SwiftTypeName>",
  "description": "<from @Metadata>",
  "properties": { ... },
  "required": [ ... ]
}
```

### Fields

| Field | Source | Description |
|-------|--------|-------------|
| `$schema` | Fixed | Always `"http://json-schema.org/draft-07/schema#"` |
| `$id` | `@RootModel(key:)` | Anchor reference using `#<key>` format |
| `type` | Inferred | Always `"object"` for root models |
| `title` | Swift type name | The actual Swift struct/class name |
| `description` | `@Metadata(description:)` | Human-readable model description |
| `properties` | `@Property` annotations | Map of property name → property schema |
| `required` | Non-optional properties | Array of property names that are required |

---

## Property Schema

Each entry in `properties` is a property schema object:

```json
"propertyName": {
  "type": "<json-type>",
  "description": "<from @Property>",
  "<constraint>": <value>
}
```

### String Properties

```swift
@Property(description: "Username", minLength: 3, maxLength: 50, pattern: "^[a-z0-9_]+$")
let username: String
```

```json
"username": {
  "type": "string",
  "description": "Username",
  "minLength": 3,
  "maxLength": 50,
  "pattern": "^[a-z0-9_]+$"
}
```

### Numeric Properties

```swift
@Property(description: "Price", min: 0.0, max: 99999.99)
let price: Double

@Property(description: "Count", min: 0, max: 1000)
let count: Int
```

```json
"price": {
  "type": "number",
  "description": "Price",
  "minimum": 0.0,
  "maximum": 99999.99
},
"count": {
  "type": "integer",
  "description": "Count",
  "minimum": 0,
  "maximum": 1000
}
```

### Boolean Properties

```swift
@Property(description: "Active status")
let isActive: Bool
```

```json
"isActive": {
  "type": "boolean",
  "description": "Active status"
}
```

### Date Properties

Swift `Date` maps to `string` with `format: "date-time"`:

```swift
@Property(description: "Timestamp")
let createdAt: Date
```

```json
"createdAt": {
  "type": "string",
  "format": "date-time",
  "description": "Timestamp"
}
```

### URL Properties

Swift `URL` maps to `string` with `format: "uri"`:

```swift
@Property(description: "Profile picture URL")
let avatarUrl: URL
```

```json
"avatarUrl": {
  "type": "string",
  "format": "uri",
  "description": "Profile picture URL"
}
```

### Array Properties

```swift
@Property(description: "List of tags", minItems: 1, maxItems: 20)
let tags: [String]
```

```json
"tags": {
  "type": "array",
  "items": { "type": "string" },
  "description": "List of tags",
  "minItems": 1,
  "maxItems": 20
}
```

### Nested Object References

When a property type is itself a `@RootModel`, it emits a `$ref`:

```swift
@Property(description: "Shipping address")
let address: Address   // Address is a @RootModel
```

```json
"address": {
  "$ref": "#address",
  "description": "Shipping address"
}
```

### Optional Properties

Optional properties (`T?`) are excluded from the `required` array:

```swift
@Property(description: "Middle name")
let middleName: String?     // → present in properties, absent from required[]
```

---

## Enum Properties

Swift enums with string raw values are emitted as `string` with an `enum` constraint:

```swift
enum Status: String {
    case active, inactive, pending
}
```

```json
"status": {
  "type": "string",
  "enum": ["active", "inactive", "pending"]
}
```

---

## Polymorphic (oneOf) Properties

When a property uses a `@PolymorphicMapping`-annotated protocol:

```json
"vehicle": {
  "oneOf": [
    { "$ref": "#car" },
    { "$ref": "#truck" }
  ],
  "discriminator": {
    "propertyName": "type",
    "mapping": {
      "car": "#car",
      "truck": "#truck"
    }
  }
}
```

---

## MetaData in the Output

The full schema array output also includes metadata per schema in the `metaData` field (Schemify internal format):

```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "$id": "#product",
  "title": "Product",
  "metaData": {
    "description": "A product in the catalog",
    "sourceFile": "Sources/Models/Product.swift"
  },
  "type": "object",
  "properties": { ... },
  "required": [ ... ]
}
```

---

## Using the Output with OpenAPI

JSON Schema Draft 07 schemas can be referenced directly in OpenAPI 3.0 `components/schemas`. Extract individual schemas with `jq`:

```bash
# Extract the Product schema for use in OpenAPI
schemify --source-path ./Sources --json-schema \
  | jq '.[] | select(."$id" == "#product")' > product-schema.json
```

Then reference in your `openapi.yaml`:

```yaml
components:
  schemas:
    Product:
      $ref: './product-schema.json'
```
