import 'package:legado_ios/models/api/api_request.dart';
import 'package:legado_ios/models/api/api_response.dart';

/// Middleware function signature
typedef MiddlewareHandler =
    Future<ApiResponse<dynamic>?> Function(
      ApiRequest request,
      NextFunction next,
    );

/// Next function to pass control to the next middleware
typedef NextFunction = Future<ApiResponse<dynamic>?> Function();

/// API middleware chain manager
class ApiMiddleware {
  final List<MiddlewareHandler> _middleware = [];

  /// Add a middleware to the chain
  void use(MiddlewareHandler handler) {
    _middleware.add(handler);
  }

  /// Execute the middleware chain
  Future<ApiResponse<dynamic>?> execute(
    ApiRequest request,
    Future<ApiResponse<dynamic>?> Function() finalHandler,
  ) async {
    int index = 0;

    Future<ApiResponse<dynamic>?> next() async {
      if (index >= _middleware.length) {
        return await finalHandler();
      }

      final currentMiddleware = _middleware[index++];
      return await currentMiddleware(request, next);
    }

    return await next();
  }

  /// Clear all middleware
  void clear() {
    _middleware.clear();
  }

  /// Get middleware count
  int get count => _middleware.length;
}

/// Logging middleware
MiddlewareHandler loggingMiddleware({bool verbose = false}) {
  return (ApiRequest request, NextFunction next) async {
    try {
      final response = await next();
      return response;
    } catch (e) {
      rethrow;
    }
  };
}

/// CORS middleware
MiddlewareHandler corsMiddleware({
  List<String>? allowedOrigins,
  List<String>? allowedMethods,
  List<String>? allowedHeaders,
  bool allowCredentials = true,
  int maxAge = 86400,
}) {
  return (ApiRequest request, NextFunction next) async {
    final response = request.httpRequest.response;
    final origin = request.header('origin');

    // Determine allowed origin
    final allowOrigin = allowedOrigins != null
        ? (allowedOrigins.contains(origin) ? origin : allowedOrigins.first)
        : origin ?? '*';

    response.headers.add('Access-Control-Allow-Origin', allowOrigin ?? '*');

    response.headers.add(
      'Access-Control-Allow-Methods',
      allowedMethods?.join(', ') ?? 'GET, POST, PUT, DELETE, OPTIONS',
    );

    response.headers.add(
      'Access-Control-Allow-Headers',
      allowedHeaders?.join(', ') ?? 'Content-Type, Authorization, X-API-Key',
    );

    if (allowCredentials) {
      response.headers.add('Access-Control-Allow-Credentials', 'true');
    }

    response.headers.add('Access-Control-Max-Age', maxAge.toString());

    // Handle preflight requests
    if (request.method == 'OPTIONS') {
      return ApiResponse.success(null, statusCode: 204);
    }

    return await next();
  };
}

/// Error handling middleware
MiddlewareHandler errorHandlerMiddleware({bool includeStackTrace = false}) {
  return (ApiRequest request, NextFunction next) async {
    try {
      return await next();
    } catch (e, stackTrace) {
      return ApiResponse.error(
        '服务器内部错误: ${e.toString()}',
        statusCode: 500,
        meta: includeStackTrace ? {'stackTrace': stackTrace.toString()} : null,
      );
    }
  };
}

/// Request timeout middleware
MiddlewareHandler timeoutMiddleware({
  Duration timeout = const Duration(seconds: 30),
}) {
  return (ApiRequest request, NextFunction next) async {
    return await next().timeout(
      timeout,
      onTimeout: () {
        return ApiResponse.error('请求超时', statusCode: 408);
      },
    );
  };
}

/// Content-Type validation middleware
MiddlewareHandler contentTypeMiddleware({
  List<String> requiredMethods = const ['POST', 'PUT', 'PATCH'],
  List<String> allowedTypes = const ['application/json'],
}) {
  return (ApiRequest request, NextFunction next) async {
    if (requiredMethods.contains(request.method)) {
      final contentType = request.contentType;

      if (contentType == null) {
        return ApiResponse.badRequest('缺少 Content-Type 头');
      }

      final isAllowed = allowedTypes.any((type) => contentType.contains(type));
      if (!isAllowed) {
        return ApiResponse.badRequest('不支持的 Content-Type: $contentType');
      }
    }

    return await next();
  };
}

/// Request size limit middleware
MiddlewareHandler requestSizeLimitMiddleware({
  int maxSizeBytes = 10 * 1024 * 1024, // 10MB default
}) {
  return (ApiRequest request, NextFunction next) async {
    final contentLength = request.headers.contentLength;

    if (contentLength > maxSizeBytes) {
      return ApiResponse.error(
        '请求体过大: $contentLength bytes (最大: $maxSizeBytes bytes)',
        statusCode: 413,
      );
    }

    return await next();
  };
}

/// Compression middleware (gzip)
MiddlewareHandler compressionMiddleware({
  int minLength = 1024, // Only compress responses > 1KB
  List<String> compressibleTypes = const [
    'application/json',
    'text/html',
    'text/css',
    'text/javascript',
    'application/javascript',
  ],
}) {
  return (ApiRequest request, NextFunction next) async {
    final response = await next();

    if (response == null) return null;

    // Check if client accepts gzip
    final acceptEncoding = request.header('accept-encoding');
    if (acceptEncoding == null || !acceptEncoding.contains('gzip')) {
      return response;
    }

    // Store compression preference in metadata
    request.metadata['compression'] = {
      'enabled': true,
      'minLength': minLength,
      'types': compressibleTypes,
    };

    return response;
  };
}

/// Cache control middleware
MiddlewareHandler cacheControlMiddleware({
  Map<String, String>? cacheRules,
  String defaultRule = 'no-cache',
}) {
  return (ApiRequest request, NextFunction next) async {
    final response = await next();

    if (response == null) return null;

    // Determine cache rule for this path
    String cacheRule = defaultRule;
    if (cacheRules != null) {
      for (final entry in cacheRules.entries) {
        if (request.path.startsWith(entry.key)) {
          cacheRule = entry.value;
          break;
        }
      }
    }

    // Add Cache-Control header
    request.httpRequest.response.headers.add('Cache-Control', cacheRule);

    return response;
  };
}

/// Security headers middleware
MiddlewareHandler securityHeadersMiddleware() {
  return (ApiRequest request, NextFunction next) async {
    final response = request.httpRequest.response;

    // Add security headers
    response.headers.add('X-Content-Type-Options', 'nosniff');
    response.headers.add('X-Frame-Options', 'DENY');
    response.headers.add('X-XSS-Protection', '1; mode=block');
    response.headers.add(
      'Strict-Transport-Security',
      'max-age=31536000; includeSubDomains',
    );

    return await next();
  };
}
