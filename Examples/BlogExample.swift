import Foundation

// MARK: - Blog/CMS Domain Examples

@Metadata(description: "Blog post with rich content and comments")
@RootModel(key: "blog_post")
struct BlogPost {
    @Property(description: "Unique post identifier")
    let id: String
    
    @Property(description: "Post title")
    let title: String
    
    @Property(description: "Post content in Markdown format")
    let content: String
    
    @Property(description: "URL-friendly slug")
    let slug: String
    
    let author: Author
    let category: ContentCategory?
    let tags: [String]
    let comments: [Comment]?
    let publishedAt: String?
    let updatedAt: String?
    
    @Property(description: "Whether post is published")
    let isPublished: Bool
    
    @Property(description: "Whether comments are enabled")
    let commentsEnabled: Bool
    
    let featuredImage: String?
}

struct Author {
    @Property(description: "Unique author identifier")
    let id: String
    
    let username: String
    let displayName: String
    let bio: String?
    let avatarUrl: String?
    
    @Property(description: "Author email", regex: ["^[^@]+@[^@]+\\.[^@]+$"])
    let email: String
    
    let socialLinks: [String: String]?
}

struct Comment {
    @Property(description: "Comment identifier")
    let id: String
    
    let author: String
    let authorEmail: String?
    
    @Property(description: "Comment text content")
    let content: String
    
    let postedAt: String
    let replies: [Comment]?
    let isApproved: Bool
}

@Metadata(description: "Content category for blog organization")
@RootModel(key: "category")
struct ContentCategory {
    @Property(description: "Category identifier")
    let id: String
    
    let name: String
    let slug: String
    let description: String?
    
    @Property(description: "Number of posts in category", min: 0)
    let postCount: Int
    
    let parentCategory: String?
}

@Metadata(description: "Page content for CMS")
@RootModel(key: "page")
struct Page {
    @Property(description: "Page identifier")
    let id: String
    
    let title: String
    let slug: String
    let content: String
    let template: String?
    let metadata: PageMetadata?
    
    let publishedAt: String?
    let updatedAt: String?
    
    @Property(description: "Whether page is published")
    let isPublished: Bool
}

struct PageMetadata {
    let metaTitle: String?
    let metaDescription: String?
    let metaKeywords: [String]?
    let ogImage: String?
}

@Metadata(description: "Media file in content library")
@RootModel(key: "media")
struct MediaFile {
    @Property(description: "Media file identifier")
    let id: String
    
    let filename: String
    let url: String
    let mimeType: String
    
    @Property(description: "File size in bytes", min: 0)
    let size: Int
    
    let uploadedBy: String
    let uploadedAt: String
    let altText: String?
    let caption: String?
}
