---
id: social-media
title: Social Media Example
sidebar_label: Social Media
sidebar_position: 3
---

# Social Media Example

A social media platform example with user profiles, posts, conversations, notifications, and hashtags. This example also demonstrates polymorphic types.

## Models

### UserProfile

```swift
@Metadata(description: "A user's public profile on the platform")
@RootModel(key: "user-profile")
struct UserProfile {
    @Property(description: "User unique identifier")
    let id: String

    @Property(description: "Username (handle)", minLength: 3, maxLength: 30, pattern: "^[a-zA-Z0-9_]+$")
    let username: String

    @Property(description: "Display name", maxLength: 60)
    let displayName: String

    @Property(description: "Bio text", maxLength: 280)
    let bio: String?

    @Property(description: "Profile picture URL")
    let avatarUrl: URL?

    @Property(description: "Number of followers", min: 0)
    let followerCount: Int

    @Property(description: "Number of accounts followed", min: 0)
    let followingCount: Int

    @Property(description: "Whether the account is verified")
    let isVerified: Bool

    @Property(description: "Account creation date")
    let joinedAt: Date
}
```

### Post

```swift
@Metadata(description: "A user-created post (text, image, or video)")
@RootModel(key: "post")
struct Post {
    @Property(description: "Post identifier")
    let id: String

    @Property(description: "Author's user ID")
    let authorId: String

    @Property(description: "Post text content", maxLength: 500)
    let text: String?

    @Property(description: "Attached media items", maxItems: 4)
    let mediaItems: [MediaAttachment]

    @Property(description: "Hashtags used in this post")
    let hashtags: [String]

    @Property(description: "Reply-to post ID (null for top-level posts)")
    let replyToId: String?

    @Property(description: "Like count", min: 0)
    let likeCount: Int

    @Property(description: "Repost count", min: 0)
    let repostCount: Int

    @Property(description: "Posted timestamp")
    let postedAt: Date
}
```

### Notification (Polymorphic)

This example demonstrates polymorphic notifications — a notification can be a `LikeNotification`, `FollowNotification`, or `ReplyNotification`.

```swift
// Protocol with discriminator
@PolymorphicMapping(
    key: "type",
    mappings: [
        "like": LikeNotification.self,
        "follow": FollowNotification.self,
        "reply": ReplyNotification.self
    ]
)
protocol Notification {}

@Metadata(description: "A notification that someone liked a post")
@RootModel(key: "like-notification")
struct LikeNotification: Notification {
    @Property(description: "Notification ID")
    let id: String

    @Property(description: "User who liked")
    let fromUserId: String

    @Property(description: "Post that was liked")
    let postId: String

    @Property(description: "When it occurred")
    let timestamp: Date

    @Property(description: "Whether the user has seen this notification")
    let isRead: Bool
}

@Metadata(description: "A notification that someone followed the user")
@RootModel(key: "follow-notification")
struct FollowNotification: Notification {
    @Property(description: "Notification ID")
    let id: String

    @Property(description: "User who followed")
    let fromUserId: String

    @Property(description: "When it occurred")
    let timestamp: Date

    @Property(description: "Whether the user has seen this notification")
    let isRead: Bool
}
```

### NotificationFeed

```swift
@Metadata(description: "A paginated feed of notifications for a user")
@RootModel(key: "notification-feed")
struct NotificationFeed {
    @Property(description: "The user this feed belongs to")
    let userId: String

    @Property(description: "Notifications, newest first", maxItems: 50)
    let items: [Notification]   // Polymorphic! → oneOf schema

    @Property(description: "Unread count", min: 0)
    let unreadCount: Int

    @Property(description: "Cursor for next page")
    let nextCursor: String?
}
```

### Hashtag

```swift
@Metadata(description: "A hashtag topic")
@RootModel(key: "hashtag")
struct Hashtag {
    @Property(description: "Hashtag text without the # symbol", pattern: "^[a-zA-Z0-9_]+$")
    let tag: String

    @Property(description: "Number of posts using this hashtag in the last 24 hours", min: 0)
    let postCount24h: Int

    @Property(description: "Whether this hashtag is currently trending")
    let isTrending: Bool
}
```

## Running the Generator

```bash
schemify \
  --source-path ./Sources/Models/Social \
  --output ./schemas/social.json \
  --json-schema \
  --macro-only
```

## Generated Schema — Polymorphic oneOf (excerpt)

The `NotificationFeed.items` property becomes a `oneOf` array:

```json
"items": {
  "type": "array",
  "maxItems": 50,
  "description": "Notifications, newest first",
  "items": {
    "oneOf": [
      { "$ref": "#like-notification" },
      { "$ref": "#follow-notification" },
      { "$ref": "#reply-notification" }
    ],
    "discriminator": {
      "propertyName": "type",
      "mapping": {
        "like": "#like-notification",
        "follow": "#follow-notification",
        "reply": "#reply-notification"
      }
    }
  }
}
```

## Key Patterns Demonstrated

| Pattern | Where Used |
|---------|-----------|
| Username regex | `UserProfile.username` (`^[a-zA-Z0-9_]+$`) |
| `maxLength` for social text | `Post.text` (500), bio (280) |
| `maxItems` on arrays | `Post.mediaItems` (4), `NotificationFeed.items` (50) |
| Polymorphic `oneOf` | `NotificationFeed.items → Notification` |
| `@PolymorphicMapping` | `LikeNotification`, `FollowNotification`, `ReplyNotification` |
| Self-pagination cursor | `NotificationFeed.nextCursor` (optional string) |
| Counters with `min: 0` | `likeCount`, `followerCount`, `postCount24h` |
