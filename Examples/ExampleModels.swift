import Foundation

// MARK: - E-Commerce Domain Examples

@Metadata(description: "Product in the catalog with pricing and inventory")
@RootModel(key: "product")
struct Product {
    @Property(description: "Unique product identifier")
    let id: String
    
    @Property(description: "Product name")
    let name: String
    
    @Property(description: "Product description")
    let description: String
    
    @Property(description: "Price in USD", min: 0.0)
    let price: Double
    
    @Property(description: "Inventory quantity", min: 0)
    let stock: Int
    
    let category: Category
    let reviews: [Review]?
    let images: [String]
}

struct Category {
    let name: String
    let slug: String
    let parentCategory: String?
}

struct Review {
    @Property(description: "Rating from 1 to 5", min: 1.0, max: 5.0)
    let rating: Double
    
    @Property(description: "Review text content")
    let comment: String
    
    let author: String
    let createdAt: String
    let verified: Bool
}

@Metadata(description: "Shopping cart order with items and customer info")
@RootModel(key: "order")
struct Order {
    @Property(description: "Unique order identifier")
    let orderId: String
    
    let items: [OrderItem]
    let customer: Customer
    let shippingAddress: Address
    let billingAddress: Address?
    
    @Property(description: "Total order amount", min: 0.0)
    let total: Double
    
    @Property(description: "Order status")
    let status: String
    
    let createdAt: String
    let updatedAt: String?
}

struct OrderItem {
    let product: Product
    
    @Property(description: "Quantity ordered", min: 1)
    let quantity: Int
    
    @Property(description: "Price at time of order", min: 0.0)
    let priceAtPurchase: Double
}

struct Customer {
    @Property(description: "Customer email address", regex: ["^[^@]+@[^@]+\\.[^@]+$"])
    let email: String
    
    let firstName: String
    let lastName: String
    let phoneNumber: String?
    let loyaltyPoints: Int?
}

struct Address {
    let street: String
    let city: String
    let state: String?
    
    @Property(description: "Postal/ZIP code")
    let zipCode: String
    
    let country: String
}

@Metadata(description: "Payment transaction")
@RootModel(key: "payment")
struct Payment {
    @Property(description: "Transaction identifier")
    let transactionId: String
    
    let orderId: String
    
    @Property(description: "Payment amount", min: 0.0)
    let amount: Double
    
    let currency: String
    let paymentMethod: PaymentMethod
    let status: String
    let processedAt: String?
}

@PolymorphicMapping(
    key: "type",
    values: [
        "credit_card": CreditCard.self,
        "paypal": PayPal.self,
        "bank_transfer": BankTransfer.self
    ]
)
struct PaymentMethod {
    let type: String
}

struct CreditCard {
    let type: String
    
    @Property(description: "Masked card number") 
    let maskedNumber: String
    
    let expiryMonth: Int
    let expiryYear: Int
    let cardholderName: String
}

struct PayPal {
    let type: String
    
    @Property(description: "PayPal email", regex: ["^[^@]+@[^@]+\\.[^@]+$"])
    let email: String
}

struct BankTransfer {
    let type: String
    
    @Property(description: "Bank account number")
    let accountNumber: String
    
    let routingNumber: String
    let bankName: String
}

