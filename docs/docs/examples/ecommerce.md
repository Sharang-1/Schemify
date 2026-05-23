---
id: ecommerce
title: E-Commerce Example
sidebar_label: E-Commerce
sidebar_position: 1
---

# E-Commerce Example

A complete example showing how to use Schemify for an e-commerce domain: products, orders, payments, and delivery.

## Models

### Product

```swift
@Metadata(description: "A product available for purchase in the catalog")
@RootModel(key: "product")
struct Product {
    @Property(description: "Unique product identifier (SKU)")
    let id: String

    @Property(description: "Product display name", minLength: 1, maxLength: 200)
    let name: String

    @Property(description: "Full product description")
    let description: String

    @Property(description: "Price in USD", min: 0.0)
    let price: Double

    @Property(description: "Product category slug")
    let category: String

    @Property(description: "Image URLs")
    let imageUrls: [URL]

    @Property(description: "Current stock count", min: 0)
    let stockCount: Int

    @Property(description: "Whether the product is currently available")
    let isAvailable: Bool
}
```

### Order

```swift
@Metadata(description: "A customer order containing one or more products")
@RootModel(key: "order")
struct Order {
    @Property(description: "Order identifier")
    let id: String

    @Property(description: "Customer identifier")
    let customerId: String

    @Property(description: "Ordered items")
    let items: [OrderItem]

    @Property(description: "Total price in USD", min: 0.0)
    let totalPrice: Double

    @Property(description: "Order placement timestamp")
    let placedAt: Date

    @Property(description: "Current order status")
    let status: OrderStatus

    @Property(description: "Selected payment method")
    let paymentMethod: PaymentMethod

    @Property(description: "Delivery information")
    let delivery: DeliveryMethod
}

enum OrderStatus: String {
    case pending, confirmed, shipped, delivered, cancelled
}
```

### Payment

```swift
@Metadata(description: "A payment transaction for an order")
@RootModel(key: "payment")
struct Payment {
    @Property(description: "Payment transaction ID")
    let transactionId: String

    @Property(description: "Associated order ID")
    let orderId: String

    @Property(description: "Amount charged in USD", min: 0.0)
    let amount: Double

    @Property(description: "Payment gateway used")
    let gateway: String

    @Property(description: "Payment status")
    let status: PaymentStatus

    @Property(description: "Transaction timestamp")
    let processedAt: Date
}

enum PaymentStatus: String {
    case pending, authorized, captured, failed, refunded
}
```

### DeliveryMethod

```swift
@Metadata(description: "The delivery option selected for an order")
@RootModel(key: "delivery-method")
struct DeliveryMethod {
    @Property(description: "Delivery provider name")
    let provider: String

    @Property(description: "Service tier (standard, express, overnight)")
    let tier: String

    @Property(description: "Estimated delivery days", min: 1, max: 30)
    let estimatedDays: Int

    @Property(description: "Delivery cost in USD", min: 0.0)
    let cost: Double

    @Property(description: "Tracking URL once shipped")
    let trackingUrl: URL?
}
```

## Running the Generator

```bash
schemify \
  --source-path ./Sources/Models/Ecommerce \
  --output ./schemas/ecommerce.json \
  --json-schema \
  --macro-only
```

## Generated Schema (excerpt)

```json
[
  {
    "$schema": "http://json-schema.org/draft-07/schema#",
    "$id": "#product",
    "type": "object",
    "title": "Product",
    "description": "A product available for purchase in the catalog",
    "properties": {
      "id": { "type": "string", "description": "Unique product identifier (SKU)" },
      "name": { "type": "string", "description": "Product display name", "minLength": 1, "maxLength": 200 },
      "description": { "type": "string", "description": "Full product description" },
      "price": { "type": "number", "description": "Price in USD", "minimum": 0.0 },
      "category": { "type": "string", "description": "Product category slug" },
      "imageUrls": {
        "type": "array",
        "items": { "type": "string", "format": "uri" },
        "description": "Image URLs"
      },
      "stockCount": { "type": "integer", "description": "Current stock count", "minimum": 0 },
      "isAvailable": { "type": "boolean", "description": "Whether the product is currently available" }
    },
    "required": ["id", "name", "description", "price", "category", "imageUrls", "stockCount", "isAvailable"]
  }
]
```

## Key Patterns Demonstrated

| Pattern | Where Used |
|---------|-----------|
| String constraints (`minLength`, `maxLength`) | `Product.name` |
| Numeric constraints (`min`) | `price`, `stockCount` |
| Array of URLs | `Product.imageUrls` |
| Enum property | `Order.status`, `Payment.status` |
| Nested `$ref` | `Order.delivery → #delivery-method` |
| Optional property | `DeliveryMethod.trackingUrl` |
| Date-time format | `Order.placedAt`, `Payment.processedAt` |
