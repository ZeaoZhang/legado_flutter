/// 书源异常基类
///
/// 所有书源相关异常的基类，用于统一错误处理和分类。
/// 上层代码可以通过 `catch (e) if (e is BookSourceException)` 捕获所有书源异常。
abstract class BookSourceException implements Exception {
  /// 错误消息
  final String message;

  /// 书源名称（可选）
  final String? bookSourceName;

  /// 书源 URL（可选）
  final String? bookSourceUrl;

  /// 原始异常（可选）
  final Object? cause;

  /// 堆栈跟踪（可选）
  final StackTrace? stackTrace;

  const BookSourceException({
    required this.message,
    this.bookSourceName,
    this.bookSourceUrl,
    this.cause,
    this.stackTrace,
  });

  /// 获取异常类型名称（用于分类和日志）
  String get typeName;

  /// 是否可重试
  bool get isRetryable => false;

  /// 是否为用户可修复的错误（如需要登录）
  bool get isUserRecoverable => false;

  @override
  String toString() {
    final buffer = StringBuffer('$typeName: $message');
    if (bookSourceName != null) {
      buffer.write('\n  书源: $bookSourceName');
    }
    if (bookSourceUrl != null) {
      buffer.write(' ($bookSourceUrl)');
    }
    if (cause != null) {
      buffer.write('\n  原因: $cause');
    }
    return buffer.toString();
  }
}

/// 书源配置异常
///
/// 当书源配置有问题时抛出，如缺少必要字段、规则格式错误等。
class BookSourceConfigException extends BookSourceException {
  /// 配置字段名称
  final String? fieldName;

  const BookSourceConfigException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.fieldName,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourceConfigException';

  @override
  bool get isUserRecoverable => true; // 用户可以修复配置
}

/// 网络异常
///
/// 网络请求失败时抛出，如连接超时、DNS 解析失败等。
class BookSourceNetworkException extends BookSourceException {
  /// HTTP 状态码（如果有）
  final int? statusCode;

  /// 请求 URL
  final String? requestUrl;

  const BookSourceNetworkException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.statusCode,
    this.requestUrl,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourceNetworkException';

  @override
  bool get isRetryable => true;
}

/// 反爬虫/WAF 异常
///
/// 被网站反爬虫机制拦截时抛出。
class BookSourceAntiBotException extends BookSourceException {
  /// 反爬虫类型（如 cloudflare, recaptcha 等）
  final String? antiBotType;

  /// 是否需要 WebView 处理
  final bool needsWebView;

  const BookSourceAntiBotException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.antiBotType,
    this.needsWebView = false,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourceAntiBotException';

  @override
  bool get isRetryable => true;

  @override
  bool get isUserRecoverable => needsWebView; // 需要用户手动验证
}

/// 解析异常
///
/// 解析网页内容或规则执行失败时抛出。
class BookSourceParseException extends BookSourceException {
  /// 规则表达式
  final String? rule;

  /// 解析阶段（search/bookInfo/toc/content）
  final String? phase;

  const BookSourceParseException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.rule,
    this.phase,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourceParseException';
}

/// 目录仍有待加载页，且已达到分页安全上限。
class BookSourceTocPageLimitException extends BookSourceException {
  final int maxPages;

  const BookSourceTocPageLimitException({
    required super.message,
    required this.maxPages,
    super.bookSourceName,
    super.bookSourceUrl,
  });

  @override
  String get typeName => 'BookSourceTocPageLimitException';
}

/// 平台能力异常
///
/// 当前平台不支持某些功能时抛出，如 WebView 在某些环境不可用。
class BookSourcePlatformException extends BookSourceException {
  /// 缺失的能力
  final String? missingCapability;

  const BookSourcePlatformException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.missingCapability,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourcePlatformException';
}

/// JavaScript 执行异常
///
/// 执行 JavaScript 规则时发生错误。
class BookSourceJsException extends BookSourceException {
  /// JS 代码片段
  final String? jsCode;

  /// JS 错误类型
  final String? jsErrorType;

  const BookSourceJsException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.jsCode,
    this.jsErrorType,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourceJsException';
}

/// 超时异常
///
/// 操作超时时抛出。
class BookSourceTimeoutException extends BookSourceException {
  /// 超时时长
  final Duration? timeout;

  /// 操作类型
  final String? operation;

  const BookSourceTimeoutException({
    required super.message,
    super.bookSourceName,
    super.bookSourceUrl,
    this.timeout,
    this.operation,
    super.cause,
    super.stackTrace,
  });

  @override
  String get typeName => 'BookSourceTimeoutException';

  @override
  bool get isRetryable => true;
}
