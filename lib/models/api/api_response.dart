/// Standard API response wrapper for all Web API endpoints
///
/// Provides consistent response structure with success/error status,
/// data payload, and error messages
class ApiResponse<T> {
  /// Whether the request was successful
  final bool isSuccess;

  /// Error message if the request failed
  final String? errorMsg;

  /// Response data payload
  final T? data;

  /// Response metadata (pagination, timing, etc.)
  final Map<String, dynamic>? meta;

  /// HTTP status code
  final int? statusCode;

  /// Timestamp of the response
  final DateTime timestamp;

  ApiResponse({
    required this.isSuccess,
    this.errorMsg,
    this.data,
    this.meta,
    this.statusCode,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? _DefaultTimestamp();

  /// Success response factory
  factory ApiResponse.success(
    T data, {
    Map<String, dynamic>? meta,
    int? statusCode,
  }) {
    return ApiResponse<T>(
      isSuccess: true,
      data: data,
      meta: meta,
      statusCode: statusCode ?? 200,
    );
  }

  /// Error response factory
  factory ApiResponse.error(
    String errorMsg, {
    T? data,
    Map<String, dynamic>? meta,
    int? statusCode,
  }) {
    return ApiResponse<T>(
      isSuccess: false,
      errorMsg: errorMsg,
      data: data,
      meta: meta,
      statusCode: statusCode ?? 500,
    );
  }

  /// Not found response factory
  factory ApiResponse.notFound(String message) {
    return ApiResponse<T>(isSuccess: false, errorMsg: message, statusCode: 404);
  }

  /// Bad request response factory
  factory ApiResponse.badRequest(String message) {
    return ApiResponse<T>(isSuccess: false, errorMsg: message, statusCode: 400);
  }

  /// Unauthorized response factory
  factory ApiResponse.unauthorized(String message) {
    return ApiResponse<T>(isSuccess: false, errorMsg: message, statusCode: 401);
  }

  /// Forbidden response factory
  factory ApiResponse.forbidden(String message) {
    return ApiResponse<T>(isSuccess: false, errorMsg: message, statusCode: 403);
  }

  /// Convert to JSON map
  ///
  /// 与原版 Legado 保持兼容，仅返回核心字段
  Map<String, dynamic> toJson() {
    return {'isSuccess': isSuccess, 'errorMsg': errorMsg ?? '', 'data': data};
  }

  /// Create from JSON map
  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic)? dataParser,
  ) {
    return ApiResponse<T>(
      isSuccess: json['isSuccess'] as bool? ?? false,
      errorMsg: json['errorMsg'] as String?,
      data: dataParser != null && json['data'] != null
          ? dataParser(json['data'])
          : json['data'] as T?,
      meta: json['meta'] as Map<String, dynamic>?,
      statusCode: json['statusCode'] as int?,
      timestamp: json['timestamp'] != null
          ? DateTime.parse(json['timestamp'] as String)
          : DateTime.now(),
    );
  }

  @override
  String toString() {
    return 'ApiResponse(isSuccess: $isSuccess, errorMsg: $errorMsg, data: $data, statusCode: $statusCode)';
  }
}

/// Paginated API response
class PaginatedApiResponse<T> extends ApiResponse<List<T>> {
  /// Current page number (1-based)
  final int page;

  /// Number of items per page
  final int pageSize;

  /// Total number of items
  final int total;

  /// Total number of pages
  final int totalPages;

  /// Whether there are more pages
  bool get hasMore => page < totalPages;

  PaginatedApiResponse({
    required super.isSuccess,
    super.errorMsg,
    super.data,
    required this.page,
    required this.pageSize,
    required this.total,
    required this.totalPages,
    super.statusCode,
  }) : super(
         meta: {
           'page': page,
           'pageSize': pageSize,
           'total': total,
           'totalPages': totalPages,
           'hasMore': page < totalPages,
         },
       );

  /// Success factory for paginated response
  factory PaginatedApiResponse.success(
    List<T> data, {
    required int page,
    required int pageSize,
    required int total,
  }) {
    final totalPages = (total / pageSize).ceil();
    return PaginatedApiResponse<T>(
      isSuccess: true,
      data: data,
      page: page,
      pageSize: pageSize,
      total: total,
      totalPages: totalPages,
      statusCode: 200,
    );
  }

  /// Error factory for paginated response
  factory PaginatedApiResponse.error(String errorMsg) {
    return PaginatedApiResponse<T>(
      isSuccess: false,
      errorMsg: errorMsg,
      page: 0,
      pageSize: 0,
      total: 0,
      totalPages: 0,
      statusCode: 500,
    );
  }
}

// Helper class for default timestamp
class _DefaultTimestamp extends DateTime {
  _DefaultTimestamp() : super(0);

  @override
  DateTime toLocal() => DateTime.now();

  @override
  String toIso8601String() => DateTime.now().toIso8601String();
}
