// ignore_for_file: undefined_identifier
/// OpenAPI 3.0 specification generator for Legado iOS Web API
class ApiDocumentation {
  static const String version = '1.0.0';
  static const String title = 'Legado iOS Web API';
  static const String description = '''
Legado iOS Web API provides remote access to book management, reading progress,
and configuration for the Legado eBook reader application.

## Features
- Book library management
- Chapter content access
- Online and offline search
- Reading progress tracking
- Bookmarks management
- Book source management
- RSS feed integration
- Configuration management
- WebDAV synchronization support

## Authentication
Most endpoints support optional authentication using JWT tokens or API keys.
Some administrative endpoints require authentication.
  ''';

  /// Generate complete OpenAPI specification
  static Map<String, dynamic> generate() {
    return {
      'openapi': '3.0.0',
      'info': _generateInfo(),
      'servers': _generateServers(),
      'tags': _generateTags(),
      'paths': _generatePaths(),
      'components': _generateComponents(),
    };
  }

  static Map<String, dynamic> _generateInfo() {
    return {
      'title': title,
      'description': description,
      'version': version,
      'contact': {'name': 'Legado iOS', 'url': 'https://github.com/legado-ios'},
      'license': {
        'name': 'GPL-3.0',
        'url': 'https://www.gnu.org/licenses/gpl-3.0.html',
      },
    };
  }

  static List<Map<String, dynamic>> _generateServers() {
    return [
      {
        'url': 'http://localhost:1122',
        'description': 'Local development server',
      },
      {
        'url': 'http://{host}:{port}',
        'description': 'Custom server',
        'variables': {
          'host': {'default': 'localhost', 'description': 'Server host'},
          'port': {'default': '1122', 'description': 'Server port'},
        },
      },
    ];
  }

  static List<Map<String, dynamic>> _generateTags() {
    return [
      {'name': 'Books', 'description': 'Book library management'},
      {'name': 'Chapters', 'description': 'Chapter content and caching'},
      {'name': 'Search', 'description': 'Search functionality'},
      {'name': 'Reading', 'description': 'Reading progress and bookmarks'},
      {'name': 'Sources', 'description': 'Book source management'},
      {'name': 'RSS', 'description': 'RSS feed operations'},
      {'name': 'Config', 'description': 'Configuration management'},
      {'name': 'Auth', 'description': 'Authentication'},
      {'name': 'System', 'description': 'System information'},
    ];
  }

  static Map<String, dynamic> _generatePaths() {
    return {
      ..._generateBookPaths(),
      ..._generateChapterPaths(),
      ..._generateSearchPaths(),
      ..._generateReadingPaths(),
      ..._generateSourcePaths(),
      ..._generateRssPaths(),
      ..._generateConfigPaths(),
      ..._generateAuthPaths(),
      ..._generateSystemPaths(),
    };
  }

  static Map<String, dynamic> _generateBookPaths() {
    return {
      '/api/books': {
        'get': {
          'tags': ['Books'],
          'summary': 'Get all books in library',
          'description': 'Retrieve list of all books in the user library',
          'responses': {
            '200': {
              'description': 'Successful response',
              'content': {
                'application/json': {
                  'schema': {'$ref': '#/components/schemas/BookListResponse'},
                },
              },
            },
          },
        },
        'post': {
          'tags': ['Books'],
          'application/json': {
            'schema': {'$ref': '#/components/schemas/Book'},
          },

          'responses': {
            '200': {'description': 'Book added successfully'},
          },
        },
      },
      '/api/books/{id}': {
        'get': {
          'tags': ['Books'],
          'summary': 'Get book details',
          'parameters': [
            {
              'name': 'id',
              'in': 'path',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Successful response'},
            '404': {'description': 'Book not found'},
          },
        },
        'put': {
          'tags': ['Books'],
          'summary': 'Update book',
          'security': [
            {'bearerAuth': []},
          ],
          'parameters': [
            {
              'name': 'id',
              'in': 'path',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {'$ref': '#/components/schemas/Book'},
              },
            },
          },
          'responses': {
            '200': {'description': 'Book updated successfully'},
          },
        },
        'delete': {
          'tags': ['Books'],
          'summary': 'Delete book',
          'security': [
            {'bearerAuth': []},
          ],
          'parameters': [
            {
              'name': 'id',
              'in': 'path',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Book deleted successfully'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateChapterPaths() {
    return {
      '/api/books/{bookId}/chapters': {
        'get': {
          'tags': ['Chapters'],
          'summary': 'Get chapter list',
          'parameters': [
            {
              'name': 'bookId',
              'in': 'path',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Successful response'},
          },
        },
      },
      '/api/chapters/{id}': {
        'get': {
          'tags': ['Chapters'],
          'summary': 'Get chapter content',
          'parameters': [
            {
              'name': 'id',
              'in': 'path',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Successful response'},
          },
        },
      },
      '/api/chapters/cache': {
        'post': {
          'tags': ['Chapters'],
          'summary': 'Cache chapters',
          'security': [
            {'bearerAuth': []},
          ],
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {
                  'type': 'object',
                  'properties': {
                    'bookUrl': {'type': 'string'},
                    'start': {'type': 'integer'},
                    'end': {'type': 'integer'},
                  },
                },
              },
            },
          },
          'responses': {
            '200': {'description': 'Chapters queued for caching'},
          },
        },
        'delete': {
          'tags': ['Chapters'],
          'summary': 'Clear chapter cache',
          'security': [
            {'bearerAuth': []},
          ],
          'responses': {
            '200': {'description': 'Cache cleared successfully'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateSearchPaths() {
    return {
      '/api/search': {
        'get': {
          'tags': ['Search'],
          'summary': 'Search books in local library',
          'parameters': [
            {
              'name': 'keyword',
              'in': 'query',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Search results'},
          },
        },
      },
      '/api/search/online': {
        'post': {
          'tags': ['Search'],
          'summary': 'Start an online search session',
          'description':
              'Starts an asynchronous full-source online search session. Poll `/api/search/results?sessionId={sessionId}` for progress, accumulated results, per-source errors, and completion state.',
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {
                  'type': 'object',
                  'required': ['keyword'],
                  'properties': {
                    'keyword': {'type': 'string'},
                    'sourceUrl': {'type': 'string', 'nullable': true},
                    'sourceType': {'type': 'string', 'nullable': true},
                    'groupName': {'type': 'string', 'nullable': true},
                    'maxConcurrent': {
                      'type': 'integer',
                      'nullable': true,
                      'description':
                          'Source concurrency limit. Currently capped to 1 for full-source JavaScriptCore stability.',
                    },
                    'timeoutSeconds': {'type': 'integer', 'nullable': true},
                    'maxResultsPerSource': {
                      'type': 'integer',
                      'nullable': true,
                      'description':
                          'Maximum retained results per source. 0 means unlimited.',
                    },
                  },
                },
              },
            },
          },
          'responses': {
            '200': {
              'description': 'Search session started',
              'content': {
                'application/json': {
                  'schema': {
                    '$ref': '#/components/schemas/SearchSessionStartResponse',
                  },
                },
              },
            },
            '400': {'description': 'Missing or invalid keyword'},
          },
        },
      },
      '/api/search/results': {
        'get': {
          'tags': ['Search'],
          'summary': 'Get online search session results',
          'description':
              'Returns accumulated progress, results, errors, and completion metadata for an online search session. Prefer `sessionId`; legacy keyword lookup may return the latest matching session or an explicit error.',
          'parameters': [
            {
              'name': 'sessionId',
              'in': 'query',
              'required': false,
              'schema': {'type': 'string'},
              'description': 'Search session id returned by /api/search/online',
            },
            {
              'name': 'keyword',
              'in': 'query',
              'required': false,
              'schema': {'type': 'string'},
              'description':
                  'Legacy lookup for the latest matching keyword session',
            },
          ],
          'responses': {
            '200': {
              'description': 'Search session progress and results',
              'content': {
                'application/json': {
                  'schema': {
                    '$ref': '#/components/schemas/SearchSessionResultsResponse',
                  },
                },
              },
            },
            '404': {'description': 'Search session not found'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateReadingPaths() {
    return {
      '/api/reading/progress': {
        'get': {
          'tags': ['Reading'],
          'summary': 'Get reading progress',
          'parameters': [
            {
              'name': 'bookUrl',
              'in': 'query',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Reading progress'},
          },
        },
        'post': {
          'tags': ['Reading'],
          'summary': 'Update reading progress',
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {'$ref': '#/components/schemas/ReadingProgress'},
              },
            },
          },
          'responses': {
            '200': {'description': 'Progress updated'},
          },
        },
      },
      '/api/bookmarks': {
        'get': {
          'tags': ['Reading'],
          'summary': 'Get bookmarks',
          'parameters': [
            {
              'name': 'bookUrl',
              'in': 'query',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'Bookmarks list'},
          },
        },
        'post': {
          'tags': ['Reading'],
          'summary': 'Add bookmark',
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {'$ref': '#/components/schemas/Bookmark'},
              },
            },
          },
          'responses': {
            '200': {'description': 'Bookmark added'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateSourcePaths() {
    return {
      '/api/sources': {
        'get': {
          'tags': ['Sources'],
          'summary': 'Get all book sources',
          'responses': {
            '200': {'description': 'Book sources list'},
          },
        },
        'post': {
          'tags': ['Sources'],
          'summary': 'Add book source',
          'security': [
            {'bearerAuth': []},
          ],
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {'$ref': '#/components/schemas/BookSource'},
              },
            },
          },
          'responses': {
            '200': {'description': 'Source added'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateRssPaths() {
    return {
      '/api/rss/sources': {
        'get': {
          'tags': ['RSS'],
          'summary': 'Get RSS sources',
          'responses': {
            '200': {'description': 'RSS sources list'},
          },
        },
      },
      '/api/rss/articles': {
        'get': {
          'tags': ['RSS'],
          'summary': 'Get RSS articles',
          'parameters': [
            {
              'name': 'sourceUrl',
              'in': 'query',
              'required': true,
              'schema': {'type': 'string'},
            },
          ],
          'responses': {
            '200': {'description': 'RSS articles'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateConfigPaths() {
    return {
      '/api/config': {
        'get': {
          'tags': ['Config'],
          'summary': 'Get configuration',
          'responses': {
            '200': {'description': 'Configuration'},
          },
        },
        'put': {
          'tags': ['Config'],
          'summary': 'Update configuration',
          'security': [
            {'bearerAuth': []},
          ],
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {'type': 'object'},
              },
            },
          },
          'responses': {
            '200': {'description': 'Configuration updated'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateAuthPaths() {
    return {
      '/api/auth/login': {
        'post': {
          'tags': ['Auth'],
          'summary': 'Login',
          'requestBody': {
            'content': {
              'application/json': {
                'schema': {'$ref': '#/components/schemas/LoginRequest'},
              },
            },
          },
          'responses': {
            '200': {'description': 'Login successful'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateSystemPaths() {
    return {
      '/api/system/info': {
        'get': {
          'tags': ['System'],
          'summary': 'Get system information',
          'responses': {
            '200': {'description': 'System info'},
          },
        },
      },
      '/api/system/health': {
        'get': {
          'tags': ['System'],
          'summary': 'Health check',
          'responses': {
            '200': {'description': 'System healthy'},
          },
        },
      },
    };
  }

  static Map<String, dynamic> _generateComponents() {
    return {
      'securitySchemes': {
        'bearerAuth': {
          'type': 'http',
          'scheme': 'bearer',
          'bearerFormat': 'JWT',
        },
        'apiKey': {'type': 'apiKey', 'in': 'header', 'name': 'X-API-Key'},
      },
      'schemas': _generateSchemas(),
    };
  }

  static Map<String, dynamic> _generateSchemas() {
    return {
      'ApiResponse': {
        'type': 'object',
        'properties': {
          'isSuccess': {'type': 'boolean'},
          'errorMsg': {'type': 'string', 'nullable': true},
          'data': {'type': 'object', 'nullable': true},
          'statusCode': {'type': 'integer'},
          'timestamp': {'type': 'string', 'format': 'date-time'},
        },
      },
      'Book': {
        'type': 'object',
        'properties': {
          'bookUrl': {'type': 'string'},
          'name': {'type': 'string'},
          'author': {'type': 'string'},
          'intro': {'type': 'string'},
          'coverUrl': {'type': 'string'},
          'kind': {'type': 'string'},
          'durChapterIndex': {'type': 'integer'},
          'durChapterPos': {'type': 'integer'},
          'durChapterTitle': {'type': 'string'},
        },
      },
      'BookListResponse': {
        'allOf': [
          {'$ref': '#/components/schemas/ApiResponse'},
          {
            'type': 'object',
            'properties': {
              'data': {
                'type': 'array',
                'items': {'$ref': '#/components/schemas/Book'},
              },
            },
          },
        ],
      },
      'SearchSessionStartResponse': {
        'type': 'object',
        'properties': {
          'isSuccess': {'type': 'boolean'},
          'errorMsg': {'type': 'string', 'nullable': true},
          'data': {
            'type': 'object',
            'properties': {
              'sessionId': {'type': 'string'},
              'keyword': {'type': 'string'},
              'status': {
                'type': 'string',
                'enum': ['searching', 'completed', 'cancelled', 'failed'],
              },
              'totalSources': {'type': 'integer'},
              'completedSources': {'type': 'integer'},
              'resultCount': {'type': 'integer'},
            },
          },
        },
      },
      'SearchSessionResultsResponse': {
        'type': 'object',
        'properties': {
          'isSuccess': {'type': 'boolean'},
          'errorMsg': {'type': 'string', 'nullable': true},
          'data': {
            'type': 'object',
            'properties': {
              'sessionId': {'type': 'string'},
              'status': {
                'type': 'string',
                'enum': ['searching', 'completed', 'cancelled', 'failed'],
              },
              'totalSources': {'type': 'integer'},
              'completedSources': {'type': 'integer'},
              'results': {
                'type': 'array',
                'items': {'$ref': '#/components/schemas/Book'},
              },
              'errors': {
                'type': 'array',
                'items': {
                  'type': 'object',
                  'properties': {
                    'sourceUrl': {'type': 'string'},
                    'sourceName': {'type': 'string', 'nullable': true},
                    'errorType': {'type': 'string'},
                    'message': {'type': 'string'},
                  },
                },
              },
              'startedAt': {'type': 'string', 'format': 'date-time'},
              'completedAt': {
                'type': 'string',
                'format': 'date-time',
                'nullable': true,
              },
            },
          },
        },
      },
      'ReadingProgress': {
        'type': 'object',
        'properties': {
          'bookUrl': {'type': 'string'},
          'durChapterIndex': {'type': 'integer'},
          'durChapterPos': {'type': 'integer'},
          'durChapterTitle': {'type': 'string'},
        },
      },
      'Bookmark': {
        'type': 'object',
        'properties': {
          'bookUrl': {'type': 'string'},
          'chapterIndex': {'type': 'integer'},
          'chapterName': {'type': 'string'},
          'chapterPos': {'type': 'integer'},
          'content': {'type': 'string'},
        },
      },
      'BookSource': {
        'type': 'object',
        'properties': {
          'bookSourceUrl': {'type': 'string'},
          'bookSourceName': {'type': 'string'},
          'bookSourceGroup': {'type': 'string'},
          'enabled': {'type': 'boolean'},
        },
      },
      'LoginRequest': {
        'type': 'object',
        'required': ['username', 'password'],
        'properties': {
          'username': {'type': 'string'},
          'password': {'type': 'string'},
        },
      },
    };
  }

  /// Generate markdown documentation
  static String generateMarkdown() {
    return '''
# Legado iOS Web API Documentation

Version: $version

## Overview

$description

## Base URL

```
http://localhost:1122
```

## Authentication

The API supports two authentication methods:

### Bearer Token (JWT)
```
Authorization: Bearer <token>
```

### API Key
```
X-API-Key: <api-key>
```

## Endpoints

### Books

#### GET /api/books
Get all books in library

#### POST /api/books
Add a new book (requires authentication)

#### GET /api/books/{id}
Get book details

#### PUT /api/books/{id}
Update book (requires authentication)

#### DELETE /api/books/{id}
Delete book (requires authentication)

### Chapters

#### GET /api/books/{bookId}/chapters
Get chapter list

#### GET /api/chapters/{id}
Get chapter content

#### POST /api/chapters/cache
Cache chapters (requires authentication)

#### DELETE /api/chapters/cache
Clear chapter cache (requires authentication)

### Search

#### GET /api/search?keyword={keyword}
Search books in local library

#### POST /api/search/online
Start an asynchronous online search session. The response includes `sessionId`,
`status`, `totalSources`, `completedSources`, and `resultCount`.

#### GET /api/search/results?sessionId={sessionId}
Get accumulated progress, results, per-source errors, and completion metadata for
an online search session. Completion is reached when `status` is `completed` and
`completedSources == totalSources`.

### Reading Progress

#### GET /api/reading/progress?bookUrl={bookUrl}
Get reading progress

#### POST /api/reading/progress
Update reading progress

### Bookmarks

#### GET /api/bookmarks?bookUrl={bookUrl}
Get bookmarks

#### POST /api/bookmarks
Add bookmark

### Book Sources

#### GET /api/sources
Get all book sources

#### POST /api/sources
Add book source (requires authentication)

### RSS

#### GET /api/rss/sources
Get RSS sources

#### GET /api/rss/articles?sourceUrl={sourceUrl}
Get RSS articles

### Configuration

#### GET /api/config
Get configuration

#### PUT /api/config
Update configuration (requires authentication)

### System

#### GET /api/system/info
Get system information

#### GET /api/system/health
Health check

## Rate Limiting

The API implements tiered rate limiting:

- **Free tier**: 60 requests per minute
- **Authenticated tier**: 300 requests per minute
- **Premium tier**: 1000 requests per minute

Rate limit information is included in response headers:
- `X-RateLimit-Limit`: Maximum requests allowed
- `X-RateLimit-Remaining`: Remaining requests
- `X-RateLimit-Reset`: Reset timestamp

## Error Handling

All errors follow this format:

```json
{
  "isSuccess": false,
  "errorCode": "ERROR_CODE",
  "errorMsg": "Error message",
  "statusCode": 400
}
```

## Response Format

All successful responses follow this format:

```json
{
  "isSuccess": true,
  "data": {},
  "statusCode": 200,
  "timestamp": "2024-01-01T00:00:00Z"
}
```
''';
  }
}
