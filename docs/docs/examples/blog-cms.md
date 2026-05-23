---
id: blog-cms
title: Blog / CMS Example
sidebar_label: Blog / CMS
sidebar_position: 2
---

# Blog / CMS Example

A content management system (CMS) example covering blog posts, pages, and media files.

## Models

### BlogPost

```swift
@Metadata(description: "A blog post article")
@RootModel(key: "blog-post")
struct BlogPost {
    @Property(description: "Post unique identifier")
    let id: String

    @Property(description: "Post URL slug", minLength: 1, maxLength: 100, pattern: "^[a-z0-9-]+$")
    let slug: String

    @Property(description: "Post title", minLength: 1, maxLength: 300)
    let title: String

    @Property(description: "Post body in Markdown format")
    let body: String

    @Property(description: "Short summary for previews", maxLength: 500)
    let excerpt: String?

    @Property(description: "Author user ID")
    let authorId: String

    @Property(description: "Canonical tag identifiers")
    let tags: [String]

    @Property(description: "Publication status")
    let status: PostStatus

    @Property(description: "When the post was published")
    let publishedAt: Date?

    @Property(description: "Cover image")
    let coverImage: MediaFile?
}

enum PostStatus: String {
    case draft, published, archived
}
```

### Page

```swift
@Metadata(description: "A static CMS page")
@RootModel(key: "page")
struct Page {
    @Property(description: "Page identifier")
    let id: String

    @Property(description: "URL path", pattern: "^/.*$")
    let path: String

    @Property(description: "Page title")
    let title: String

    @Property(description: "Page content in Markdown")
    let content: String

    @Property(description: "SEO metadata title")
    let metaTitle: String?

    @Property(description: "SEO meta description", maxLength: 160)
    let metaDescription: String?

    @Property(description: "Whether the page is publicly visible")
    let isPublished: Bool

    @Property(description: "Last updated timestamp")
    let updatedAt: Date
}
```

### MediaFile

```swift
@Metadata(description: "An uploaded media asset (image, video, or document)")
@RootModel(key: "media-file")
struct MediaFile {
    @Property(description: "Media file identifier")
    let id: String

    @Property(description: "File name with extension")
    let filename: String

    @Property(description: "MIME type (e.g. 'image/jpeg')")
    let mimeType: String

    @Property(description: "File size in bytes", min: 1)
    let sizeBytes: Int

    @Property(description: "CDN URL for the original file")
    let url: URL

    @Property(description: "Thumbnail URL for images/videos")
    let thumbnailUrl: URL?

    @Property(description: "Alt text for images")
    let altText: String?

    @Property(description: "Upload timestamp")
    let uploadedAt: Date
}
```

## Running the Generator

```bash
schemify \
  --source-path ./Sources/Models/CMS \
  --output ./schemas/cms.json \
  --json-schema \
  --macro-only
```

## Generated Schema (excerpt)

```json
[
  {
    "$schema": "http://json-schema.org/draft-07/schema#",
    "$id": "#blog-post",
    "type": "object",
    "title": "BlogPost",
    "description": "A blog post article",
    "properties": {
      "id": { "type": "string", "description": "Post unique identifier" },
      "slug": {
        "type": "string",
        "description": "Post URL slug",
        "minLength": 1,
        "maxLength": 100,
        "pattern": "^[a-z0-9-]+$"
      },
      "title": { "type": "string", "description": "Post title", "minLength": 1, "maxLength": 300 },
      "body": { "type": "string", "description": "Post body in Markdown format" },
      "excerpt": { "type": "string", "description": "Short summary for previews", "maxLength": 500 },
      "authorId": { "type": "string", "description": "Author user ID" },
      "tags": {
        "type": "array",
        "items": { "type": "string" },
        "description": "Canonical tag identifiers"
      },
      "status": {
        "type": "string",
        "description": "Publication status",
        "enum": ["draft", "published", "archived"]
      },
      "publishedAt": { "type": "string", "format": "date-time", "description": "When the post was published" },
      "coverImage": { "$ref": "#media-file", "description": "Cover image" }
    },
    "required": ["id", "slug", "title", "body", "authorId", "tags", "status"]
  }
]
```

## Key Patterns Demonstrated

| Pattern | Where Used |
|---------|-----------|
| Regex pattern constraint | `BlogPost.slug` (`^[a-z0-9-]+$`) |
| `maxLength` on optional | `BlogPost.excerpt` |
| Optional date | `BlogPost.publishedAt` |
| Enum with string raw values | `BlogPost.status` |
| Nested `$ref` | `BlogPost.coverImage → #media-file` |
| URL path pattern | `Page.path` (`^/.*$`) |
| URI-formatted URL | `MediaFile.url`, `MediaFile.thumbnailUrl` |
| Byte-size minimum | `MediaFile.sizeBytes` (`min: 1`) |
