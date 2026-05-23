import Foundation

// MARK: - Social Media Domain Examples

@Metadata(description: "User profile with social connections")
@RootModel(key: "user_profile")
struct UserProfile {
    @Property(description: "Unique user identifier")
    let userId: String
    
    @Property(description: "Username (handle)")
    let username: String
    
    let displayName: String
    let bio: String?
    let avatarUrl: String?
    let coverImageUrl: String?
    
    @Property(description: "User email", regex: ["^[^@]+@[^@]+\\.[^@]+$"])
    let email: String
    
    @Property(description: "Account creation date")
    let createdAt: String
    
    let location: String?
    let website: String?
    
    @Property(description: "Whether account is verified")
    let isVerified: Bool
    
    @Property(description: "Whether account is private")
    let isPrivate: Bool
    
    let followers: [UserReference]
    let following: [UserReference]
    let posts: [Post]?
}

struct UserReference {
    let userId: String
    let username: String
    let displayName: String
    let avatarUrl: String?
}

@Metadata(description: "Social media post")
@RootModel(key: "post")
struct Post {
    @Property(description: "Unique post identifier")
    let postId: String
    
    let author: UserReference
    
    @Property(description: "Post text content")
    let content: String
    
    let mediaUrls: [String]?
    let hashtags: [String]?
    let mentions: [String]?
    
    let likes: [Like]
    let comments: [PostComment]
    let shares: [Share]?
    
    @Property(description: "Post creation timestamp")
    let postedAt: String
    
    let editedAt: String?
    
    @Property(description: "Whether post is pinned to profile")
    let isPinned: Bool
    
    @Property(description: "Post visibility setting")
    let visibility: String
}

struct Like {
    let user: UserReference
    let likedAt: String
}

struct PostComment {
    @Property(description: "Comment identifier")
    let commentId: String
    
    let author: UserReference
    
    @Property(description: "Comment text")
    let text: String
    
    let commentedAt: String
    let likes: [Like]?
    let replies: [PostComment]?
}

struct Share {
    let user: UserReference
    let sharedAt: String
    let comment: String?
}

@Metadata(description: "Direct message conversation")
@RootModel(key: "conversation")
struct Conversation {
    @Property(description: "Conversation identifier")
    let conversationId: String
    
    let participants: [UserReference]
    let messages: [Message]
    let createdAt: String
    let updatedAt: String
}

struct Message {
    @Property(description: "Message identifier")
    let messageId: String
    
    let sender: UserReference
    
    @Property(description: "Message content")
    let text: String
    
    let sentAt: String
    let readAt: String?
    let attachments: [String]?
    
    @Property(description: "Whether message was edited")
    let isEdited: Bool
}

@Metadata(description: "Notification for user activity")
@RootModel(key: "notification")
struct Notification {
    @Property(description: "Notification identifier")
    let notificationId: String
    
    let recipient: String
    
    @Property(description: "Notification type (like, comment, follow, etc.)")
    let type: String
    
    let actor: UserReference
    let content: String
    let relatedPost: String?
    let createdAt: String
    
    @Property(description: "Whether notification has been read")
    let isRead: Bool
}

@Metadata(description: "Hashtag with trending information")
@RootModel(key: "hashtag")
struct Hashtag {
    let tag: String
    
    @Property(description: "Number of posts with this hashtag", min: 0)
    let postCount: Int
    
    @Property(description: "Whether hashtag is currently trending")
    let isTrending: Bool
    
    let relatedTags: [String]?
}
