import 'dart:io';

/// Standard API request wrapper for incoming HTTP requests
///
/// Provides convenient access to request data including query parameters,
/// body, headers, and authentication information
class ApiRequest {
  /// The original HttpRequest object
  final HttpRequest httpRequest;

  /// Request URI
  Uri get uri => httpRequest.uri;

  /// Request path
  String get path => httpRequest.uri.path;

  /// HTTP method (GET, POST, PUT, DELETE, etc.)
  String get method => httpRequest.method;

  /// Query parameters
  Map<String, String> get queryParameters => httpRequest.uri.queryParameters;

  /// Request headers
  HttpHeaders get headers => httpRequest.headers;

  /// Request body (must be set externally after reading stream)
  String? body;

  /// Parsed JSON body (must be set externally)
  Map<String, dynamic>? jsonBody;

  /// Authenticated user information (set by auth middleware)
  AuthUser? user;

  /// Request metadata (timing, IP, etc.)
  final Map<String, dynamic> metadata = {};

  ApiRequest(this.httpRequest);

  /// Get a query parameter by name
  String? param(String name) => queryParameters[name];

  /// Get a query parameter with a default value
  String paramOr(String name, String defaultValue) =>
      queryParameters[name] ?? defaultValue;

  /// Get an integer query parameter
  int? intParam(String name) {
    final value = queryParameters[name];
    return value != null ? int.tryParse(value) : null;
  }

  /// Get a boolean query parameter
  bool boolParam(String name, {bool defaultValue = false}) {
    final value = queryParameters[name]?.toLowerCase();
    if (value == null) return defaultValue;
    return value == 'true' || value == '1' || value == 'yes';
  }

  /// Get a header value
  String? header(String name) => headers.value(name);

  /// Get client IP address
  String get clientIp {
    // Check X-Forwarded-For header first (for proxied requests)
    final forwardedFor = header('x-forwarded-for');
    if (forwardedFor != null) {
      return forwardedFor.split(',').first.trim();
    }

    // Check X-Real-IP header
    final realIp = header('x-real-ip');
    if (realIp != null) {
      return realIp;
    }

    // Fall back to remote address
    return httpRequest.connectionInfo?.remoteAddress.address ?? 'unknown';
  }

  /// Get User-Agent header
  String? get userAgent => header('user-agent');

  /// Get Authorization header
  String? get authorization => header('authorization');

  /// Check if user is authenticated
  bool get isAuthenticated => user != null;

  /// Check if request accepts JSON
  bool get acceptsJson {
    final accept = header('accept');
    return accept != null &&
        (accept.contains('application/json') || accept.contains('*/*'));
  }

  /// Get content type
  String? get contentType => headers.contentType?.toString();

  /// Check if request is JSON
  bool get isJson => contentType?.contains('application/json') ?? false;

  @override
  String toString() {
    return 'ApiRequest($method $path)';
  }
}

/// Authenticated user information
class AuthUser {
  /// User ID
  final String id;

  /// Username
  final String username;

  /// User roles/permissions
  final List<String> roles;

  /// Additional user data
  final Map<String, dynamic> metadata;

  AuthUser({
    required this.id,
    required this.username,
    this.roles = const [],
    this.metadata = const {},
  });

  /// Check if user has a specific role
  bool hasRole(String role) => roles.contains(role);

  /// Check if user has any of the specified roles
  bool hasAnyRole(List<String> checkRoles) {
    return checkRoles.any((role) => roles.contains(role));
  }

  /// Check if user has all of the specified roles
  bool hasAllRoles(List<String> checkRoles) {
    return checkRoles.every((role) => roles.contains(role));
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'roles': roles,
      'metadata': metadata,
    };
  }

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    return AuthUser(
      id: json['id'] as String,
      username: json['username'] as String,
      roles:
          (json['roles'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      metadata: json['metadata'] as Map<String, dynamic>? ?? {},
    );
  }
}
