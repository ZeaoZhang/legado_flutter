# Legado iOS Web API

Version: 1.0.0

## Overview

The Legado iOS Web API provides comprehensive remote access to the Legado eBook reader functionality. It enables remote control, data synchronization, and integration with other applications.

## Features

### Core Functionality
- **Book Management**: CRUD operations for books in the library
- **Chapter Access**: Retrieve and cache chapter content
- **Search**: Local and online book search capabilities
- **Reading Progress**: Track and sync reading progress across devices
- **Bookmarks**: Manage reading bookmarks
- **Book Sources**: Configure and manage book sources
- **RSS Integration**: Manage RSS feeds and articles
- **Configuration**: Application settings management

### Advanced Features
- **Authentication**: JWT and API Key based authentication
- **Rate Limiting**: Tiered rate limits based on authentication
- **Caching**: Intelligent response caching
- **Middleware**: CORS, logging, compression support
- **OpenAPI Documentation**: Auto-generated API documentation

## Quick Start

### Starting the Server

```dart
import 'package:legado_ios/apis/web/web_server_service.dart';

// Initialize and start the server
final server = WebServerService();
await server.start(port: 1122);

// Server is now running at http://localhost:1122
```

### Making API Requests

```bash
# Get all books
curl http://localhost:1122/api/books

# Search books
curl "http://localhost:1122/api/search?keyword=玄幻"

# Get reading progress
curl "http://localhost:1122/api/reading/progress?bookUrl=https://example.com/book1"
```

## Authentication

The API supports multiple authentication methods:

### 1. JWT Bearer Token

```bash
# Login to get token
curl -X POST http://localhost:1122/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"username":"admin","password":"password"}'

# Use token in requests
curl http://localhost:1122/api/books \
  -H "Authorization: Bearer YOUR_TOKEN"
```

### 2. API Key

```bash
# Use API key in header
curl http://localhost:1122/api/books \
  -H "X-API-Key: YOUR_API_KEY"

# Or as query parameter
curl "http://localhost:1122/api/books?apiKey=YOUR_API_KEY"
```

### 3. Basic Authentication

```bash
curl http://localhost:1122/api/books \
  -u username:password
```

## API Endpoints

### Books

#### Get All Books
```
GET /api/books
```

Response:
```json
{
  "isSuccess": true,
  "data": [
    {
      "bookUrl": "https://example.com/book1",
      "name": "测试书籍",
      "author": "作者名",
      "intro": "简介",
      "coverUrl": "https://example.com/cover.jpg",
      "durChapterIndex": 5,
      "durChapterTitle": "第六章"
    }
  ],
  "timestamp": "2024-01-01T00:00:00Z"
}
```

#### Add Book
```
POST /api/books
```

Request:
```json
{
  "bookUrl": "https://example.com/book1",
  "name": "新书",
  "author": "作者"
}
```

### Chapters

#### Get Chapter List
```
GET /api/books/{bookId}/chapters
```

#### Get Chapter Content
```
GET /api/chapters/{id}?bookUrl=xxx&index=0
```

#### Cache Chapters
```
POST /api/chapters/cache
```

Request:
```json
{
  "bookUrl": "https://example.com/book1",
  "start": 0,
  "end": 10
}
```

### Search

#### Local Search
```
GET /api/search?keyword=玄幻
```

#### Online Search
```
POST /api/search/online
```

Starts an asynchronous online search session across enabled searchable sources.
The response returns a `sessionId`; use it to poll `/api/search/results`.

Request:
```json
{
  "keyword": "玄幻小说",
  "sourceUrl": "https://example.com",
  "sourceType": "book",
  "groupName": "默认分组",
  "maxConcurrent": 1,
  "timeoutSeconds": 30,
  "maxResultsPerSource": 5
}
```

Response:
```json
{
  "isSuccess": true,
  "errorMsg": "",
  "data": {
    "sessionId": "search_20260606_121234",
    "keyword": "玄幻小说",
    "status": "searching",
    "totalSources": 236,
    "completedSources": 0,
    "resultCount": 0
  }
}
```

Optional request fields:

| Field | Description |
|-------|-------------|
| `sourceUrl` | Limit the search to one source. Omit to search all enabled searchable sources. |
| `sourceType` | Limit by source type when supported. |
| `groupName` | Limit by source group when supported. |
| `maxConcurrent` | Source concurrency limit. The backend currently caps this to 1 to keep full-source JavaScriptCore searches stable. |
| `timeoutSeconds` | Override per-source timeout. |
| `maxResultsPerSource` | Maximum retained results per source. Use 0 for no limit. |

#### Search Results
```
GET /api/search/results?sessionId=search_20260606_121234
```

Returns accumulated progress, results, per-source errors, and completion
metadata for the session. A session is complete when `status` is `completed`
and `completedSources` equals `totalSources`.

Response while running:
```json
{
  "isSuccess": true,
  "errorMsg": "",
  "data": {
    "sessionId": "search_20260606_121234",
    "status": "searching",
    "totalSources": 236,
    "completedSources": 42,
    "results": [
      {
        "bookUrl": "https://example.com/book1",
        "book_url": "https://example.com/book1",
        "name": "玄幻小说",
        "author": "作者名",
        "origin": "https://example.com",
        "originName": "示例书源",
        "origin_name": "示例书源"
      }
    ],
    "errors": [
      {
        "sourceUrl": "https://broken.example.com",
        "sourceName": "失效书源",
        "errorType": "network",
        "message": "Request timeout"
      }
    ],
    "startedAt": "2026-06-06T12:12:34Z",
    "completedAt": null
  }
}
```

Response after completion:
```json
{
  "isSuccess": true,
  "errorMsg": "",
  "data": {
    "sessionId": "search_20260606_121234",
    "status": "completed",
    "totalSources": 236,
    "completedSources": 236,
    "results": [],
    "errors": [],
    "startedAt": "2026-06-06T12:12:34Z",
    "completedAt": "2026-06-06T12:14:02Z"
  }
}
```

If a single source fails, the session continues and records the failure in
`errors`. `GET /api/search/results?keyword=玄幻小说` is a legacy lookup and may
return the latest matching session or an explicit error; prefer `sessionId`.

#### Search History
```
GET /api/search/history
DELETE /api/search/history
```

### Reading Progress

#### Get Progress
```
GET /api/reading/progress?bookUrl=xxx
```

#### Update Progress
```
POST /api/reading/progress
```

Request:
```json
{
  "bookUrl": "https://example.com/book1",
  "durChapterIndex": 5,
  "durChapterPos": 1024,
  "durChapterTitle": "第六章"
}
```

### Bookmarks

#### Get Bookmarks
```
GET /api/bookmarks?bookUrl=xxx
```

#### Add Bookmark
```
POST /api/bookmarks
```

Request:
```json
{
  "bookUrl": "https://example.com/book1",
  "chapterIndex": 5,
  "chapterName": "第六章",
  "chapterPos": 1024,
  "content": "书签内容"
}
```

### Book Sources

#### Get All Sources
```
GET /api/sources
```

#### Add Source
```
POST /api/sources
```

#### Import Sources
```
POST /api/sources/import
```

Request:
```json
[
  {
    "bookSourceUrl": "https://example.com",
    "bookSourceName": "示例书源",
    "enabled": true
  }
]
```

### Configuration

#### Get Configuration
```
GET /api/config
```

#### Update Configuration
```
PUT /api/config
```

Request:
```json
{
  "theme": "dark",
  "fontSize": 18,
  "lineSpacing": 1.8
}
```

#### Export Configuration
```
POST /api/config/export
```

#### Import Configuration
```
POST /api/config/import
```

### RSS

#### Get RSS Sources
```
GET /api/rss/sources
```

#### Get RSS Articles
```
GET /api/rss/articles?sourceUrl=xxx
```

#### Mark as Read
```
POST /api/rss/articles/read
```

Mark an article as read. Accepts two forward-compatible payload shapes:

**Origin + link (recommended):**

```json
{
  "origin": "https://source.example/feed.xml",
  "link": "https://example.com/article1"
}
```

**Link only (auto-resolution):**

```json
{
  "link": "https://example.com/article1"
}
```

| Field | Type | Required | Description |
|-------|------|----------|-------------|
| `origin` | string | Recommended | The RSS source URL. Omit to resolve by `link` alone. |
| `link` | string | **Yes** | The article permalink. |

When `origin` is omitted the server resolves the link across all sources:
- A single match → the article is marked read and the resolved origin is returned.
- No matches → `404 Not Found`.
- Multiple matches → `400 Bad Request` with a disambiguation hint; re-submit with `origin`.

### System

#### System Information
```
GET /api/system/info
```

Response:
```json
{
  "version": "1.0.0",
  "platform": "ios",
  "apiVersion": "v1"
}
```

#### Health Check
```
GET /api/system/health
```

Response:
```json
{
  "status": "healthy",
  "timestamp": "2024-01-01T00:00:00Z"
}
```

## Rate Limiting

The API implements tiered rate limiting:

| Tier | Requests/Minute | Authentication |
|------|----------------|----------------|
| Free | 60 | None |
| Authenticated | 300 | JWT/API Key |
| Premium | 1000 | JWT/API Key + Role |

Rate limit information is included in response headers:
- `X-RateLimit-Limit`: Maximum requests allowed
- `X-RateLimit-Remaining`: Remaining requests
- `X-RateLimit-Reset`: Reset timestamp (milliseconds)
- `X-RateLimit-Tier`: Current tier (free/authenticated/premium)

## Error Handling

All errors follow a consistent format:

```json
{
  "isSuccess": false,
  "errorCode": "NOT_FOUND",
  "errorMsg": "书籍不存在",
  "statusCode": 404,
  "timestamp": "2024-01-01T00:00:00Z"
}
```

### Common Error Codes

| Code | Status | Description |
|------|--------|-------------|
| BAD_REQUEST | 400 | Invalid request parameters |
| UNAUTHORIZED | 401 | Missing or invalid authentication |
| FORBIDDEN | 403 | Insufficient permissions |
| NOT_FOUND | 404 | Resource not found |
| RATE_LIMIT_EXCEEDED | 429 | Too many requests |
| INTERNAL_SERVER_ERROR | 500 | Server error |

## Response Format

All successful responses follow this structure:

```json
{
  "isSuccess": true,
  "data": {},
  "statusCode": 200,
  "timestamp": "2024-01-01T00:00:00Z",
  "meta": {} // Optional metadata
}
```

## Pagination

Endpoints that return lists support pagination:

```
GET /api/books?page=1&pageSize=20
```

Paginated responses include metadata:

```json
{
  "isSuccess": true,
  "data": [],
  "meta": {
    "page": 1,
    "pageSize": 20,
    "total": 100,
    "totalPages": 5,
    "hasMore": true
  }
}
```

## Caching

The API automatically caches GET responses based on endpoint type:

| Endpoint Type | Cache Duration |
|--------------|----------------|
| Static data (config, system) | 30 minutes |
| Book sources, search | 5 minutes |
| Book list, chapters | 1 minute |
| Reading progress | No cache |

Cache can be bypassed with the `Cache-Control: no-cache` header.

## CORS

CORS is enabled by default for all origins. Custom CORS configuration:

```dart
corsMiddleware(
  allowedOrigins: ['https://example.com'],
  allowedMethods: ['GET', 'POST', 'PUT', 'DELETE'],
  allowCredentials: true,
)
```

## Middleware

### Built-in Middleware

1. **Logging**: Request/response logging
2. **CORS**: Cross-origin resource sharing
3. **Error Handler**: Centralized error handling
4. **Rate Limiter**: Request rate limiting
5. **Authentication**: JWT/API key validation
6. **Compression**: Response compression (gzip)
7. **Security Headers**: Security-related HTTP headers
8. **Timeout**: Request timeout handling

### Custom Middleware

```dart
MiddlewareHandler customMiddleware() {
  return (ApiRequest request, NextFunction next) async {
    // Pre-processing
    print('Processing: ${request.path}');

    // Continue to next middleware
    final response = await next();

    // Post-processing
    print('Completed: ${request.path}');

    return response;
  };
}

// Register middleware
apiRouter.middleware.use(customMiddleware());
```

## Architecture

### Components

```
├── models/api/          # API models
│   ├── api_request.dart    # Request wrapper
│   ├── api_response.dart   # Response wrapper
│   ├── api_error.dart      # Error handling
│   └── api_auth.dart       # Authentication models
├── apis/web/
│   ├── web_controllers/    # API controllers
│   │   ├── book_controller.dart
│   │   ├── chapter_controller.dart
│   │   ├── search_controller.dart
│   │   ├── reading_controller.dart
│   │   ├── config_controller.dart
│   │   └── rss_controller.dart
│   ├── middleware/         # Middleware
│   │   ├── api_middleware.dart
│   │   └── rate_limiter.dart
│   ├── auth/              # Authentication
│   │   ├── jwt_service.dart
│   │   ├── api_key_service.dart
│   │   └── auth_middleware.dart
│   ├── api_router.dart    # Central router
│   ├── api_cache.dart     # Response caching
│   └── api_documentation.dart  # OpenAPI docs
```

### Request Flow

```
1. HTTP Request
   ↓
2. ApiRouter
   ↓
3. Middleware Chain
   - Logging
   - CORS
   - Authentication
   - Rate Limiting
   - Error Handling
   ↓
4. Route Handler
   ↓
5. Controller
   ↓
6. Repository/Service
   ↓
7. Response
```

## Configuration

### Server Configuration

```dart
final config = WebServerConfig();
await config.initialize();

// Configure server
config.port = 1122;
config.requireAuth = true;
config.username = 'admin';
config.password = 'secure_password';
await config.setAllowRemoteAccess(true);
config.autoStart = false;
```

### Router Configuration

```dart
final router = ApiRouter();
await router.initialize(
  jwtSecret: 'your_secret_key',
  enableAuth: true,
  enableRateLimit: true,
  verbose: true, // Detailed logging
);
```

## Security Best Practices

1. **Change Default Credentials**: Update default JWT secret in production
2. **Enable Authentication**: Require auth for sensitive endpoints
3. **Use HTTPS**: Deploy with SSL/TLS in production
4. **Rate Limiting**: Prevent abuse with rate limits
5. **Input Validation**: Validate all input parameters
6. **API Keys**: Use API keys for automated access
7. **CORS Configuration**: Restrict allowed origins in production
8. **Audit Logging**: Log all API access

## Performance Optimization

1. **Response Caching**: Enabled for GET requests
2. **Compression**: Gzip compression for responses > 1KB
3. **Connection Pooling**: Reuse HTTP connections
4. **Async Processing**: All I/O operations are async
5. **Request Timeout**: 30-second default timeout
6. **Content Size Limit**: 10MB request body limit

## Testing

### Manual Testing

```bash
# Test health check
curl http://localhost:1122/api/system/health

# Test authentication
curl -X POST http://localhost:1122/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{"username":"admin","password":"password"}'

# Test rate limiting
for i in {1..100}; do
  curl http://localhost:1122/api/books
done
```

### Integration Testing

```dart
test('Get books endpoint', () async {
  final response = await http.get(
    Uri.parse('http://localhost:1122/api/books'),
  );

  expect(response.statusCode, 200);

  final json = jsonDecode(response.body);
  expect(json['isSuccess'], true);
});
```

## Troubleshooting

### Common Issues

**Server won't start**
- Check if port is already in use
- Verify network permissions
- Check firewall settings

**Authentication fails**
- Verify JWT secret configuration
- Check token expiration
- Validate credentials

**Rate limit exceeded**
- Wait for rate limit reset
- Use authentication for higher limits
- Implement request queuing

**CORS errors**
- Check allowed origins configuration
- Verify request headers
- Enable credentials if needed

## OpenAPI Documentation

Access the OpenAPI specification:

```bash
curl http://localhost:1122/api/documentation
```

Import into Swagger UI, Postman, or other API tools for interactive documentation.

## Version History

### v1.0.0 (2024-01-01)
- Initial release
- Basic CRUD operations
- JWT authentication
- Rate limiting
- OpenAPI documentation

## License

GPL-3.0

## Support

For issues, questions, or contributions, visit:
- GitHub: https://github.com/legado-ios
- Documentation: https://legado-ios.github.io/docs
