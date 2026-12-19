/// API error codes for consistent error handling
enum ApiErrorCode {
  // Client errors (4xx)
  badRequest('BAD_REQUEST', 400),
  unauthorized('UNAUTHORIZED', 401),
  forbidden('FORBIDDEN', 403),
  notFound('NOT_FOUND', 404),
  methodNotAllowed('METHOD_NOT_ALLOWED', 405),
  conflict('CONFLICT', 409),
  unprocessableEntity('UNPROCESSABLE_ENTITY', 422),
  tooManyRequests('TOO_MANY_REQUESTS', 429),

  // Server errors (5xx)
  internalServerError('INTERNAL_SERVER_ERROR', 500),
  notImplemented('NOT_IMPLEMENTED', 501),
  serviceUnavailable('SERVICE_UNAVAILABLE', 503),

  // Custom application errors
  validationError('VALIDATION_ERROR', 400),
  authenticationFailed('AUTHENTICATION_FAILED', 401),
  tokenExpired('TOKEN_EXPIRED', 401),
  tokenInvalid('TOKEN_INVALID', 401),
  permissionDenied('PERMISSION_DENIED', 403),
  resourceNotFound('RESOURCE_NOT_FOUND', 404),
  resourceAlreadyExists('RESOURCE_ALREADY_EXISTS', 409),
  rateLimitExceeded('RATE_LIMIT_EXCEEDED', 429),
  databaseError('DATABASE_ERROR', 500),
  externalServiceError('EXTERNAL_SERVICE_ERROR', 500);

  final String code;
  final int statusCode;

  const ApiErrorCode(this.code, this.statusCode);
}

/// API error response
class ApiError implements Exception {
  /// Error code
  final ApiErrorCode errorCode;

  /// Error message
  final String message;

  /// Additional error details
  final Map<String, dynamic>? details;

  /// Stack trace (only in debug mode)
  final StackTrace? stackTrace;

  ApiError({
    required this.errorCode,
    required this.message,
    this.details,
    this.stackTrace,
  });

  /// Create a bad request error
  factory ApiError.badRequest(String message, {Map<String, dynamic>? details}) {
    return ApiError(
      errorCode: ApiErrorCode.badRequest,
      message: message,
      details: details,
    );
  }

  /// Create an unauthorized error
  factory ApiError.unauthorized(String message) {
    return ApiError(errorCode: ApiErrorCode.unauthorized, message: message);
  }

  /// Create a forbidden error
  factory ApiError.forbidden(String message) {
    return ApiError(errorCode: ApiErrorCode.forbidden, message: message);
  }

  /// Create a not found error
  factory ApiError.notFound(String message) {
    return ApiError(errorCode: ApiErrorCode.notFound, message: message);
  }

  /// Create a validation error
  factory ApiError.validation(String message, Map<String, dynamic> errors) {
    return ApiError(
      errorCode: ApiErrorCode.validationError,
      message: message,
      details: {'validationErrors': errors},
    );
  }

  /// Create a rate limit error
  factory ApiError.rateLimitExceeded({int? retryAfter}) {
    return ApiError(
      errorCode: ApiErrorCode.rateLimitExceeded,
      message: '请求频率过高，请稍后再试',
      details: retryAfter != null ? {'retryAfter': retryAfter} : null,
    );
  }

  /// Create an internal server error
  factory ApiError.internal(String message, {StackTrace? stackTrace}) {
    return ApiError(
      errorCode: ApiErrorCode.internalServerError,
      message: message,
      stackTrace: stackTrace,
    );
  }

  /// HTTP status code
  int get statusCode => errorCode.statusCode;

  /// Convert to JSON map
  ///
  /// 与原版 Legado 保持兼容，仅返回核心字段
  Map<String, dynamic> toJson({bool includeStackTrace = false}) {
    final json = <String, dynamic>{
      'isSuccess': false,
      'errorMsg': message,
      'data': details,
    };

    // 在 debug 模式下可以在 data 中包含额外信息
    if (includeStackTrace && stackTrace != null) {
      if (json['data'] == null) {
        json['data'] = {};
      }
      if (json['data'] is Map<String, dynamic>) {
        (json['data'] as Map<String, dynamic>)['stackTrace'] = stackTrace
            .toString();
        (json['data'] as Map<String, dynamic>)['errorCode'] = errorCode.code;
      }
    }

    return json;
  }

  @override
  String toString() {
    return 'ApiError(${errorCode.code}): $message';
  }
}

/// Validation error for specific fields
class ValidationError {
  final String field;
  final String message;
  final dynamic value;

  ValidationError({required this.field, required this.message, this.value});

  Map<String, dynamic> toJson() {
    return {
      'field': field,
      'message': message,
      if (value != null) 'value': value,
    };
  }

  @override
  String toString() => '$field: $message';
}

/// Collection of validation errors
class ValidationErrors {
  final List<ValidationError> errors;

  ValidationErrors(this.errors);

  bool get isEmpty => errors.isEmpty;
  bool get isNotEmpty => errors.isNotEmpty;

  /// Add a validation error
  void add(String field, String message, {dynamic value}) {
    errors.add(ValidationError(field: field, message: message, value: value));
  }

  /// Convert to map for JSON serialization
  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{};
    for (final error in errors) {
      map[error.field] = error.message;
    }
    return map;
  }

  /// Convert to list for JSON serialization
  List<Map<String, dynamic>> toList() {
    return errors.map((e) => e.toJson()).toList();
  }

  @override
  String toString() {
    return errors.map((e) => e.toString()).join(', ');
  }
}
