/// 认证失败的类型
enum AuthFailureType {
  /// Cookie 缺失（需要用户登录获取 Cookie）
  cookieMissing,

  /// Token 过期（JWT/Authorization 等 header 中的 token 已失效）
  tokenExpired,

  /// 其他认证失败
  other,
}

/// "需要登录"的结构化异常
///
/// 当检测到书源需要用户登录才能访问内容时抛出此异常。
/// 携带足够的上下文信息，供 UI 层显示友好的错误提示和触发登录流程。
///
/// 支持两种场景：
/// 1. Cookie 缺失：设置 [cookieKey] 和 [domain]
/// 2. Token 过期：设置 [authErrorCode] 和 [authErrorMessage]
class NeedsLoginException implements Exception {
  /// 书源名称（例如 "起点读书"）
  final String bookSourceName;

  /// 书源 URL（例如 "https://m.qidian.com"）
  final String bookSourceUrl;

  /// 需要登录的域名（例如 "qidian.com"）
  /// 对于 Cookie 缺失场景必填
  final String? domain;

  /// 缺失的 cookie 键名（例如 "_csrfToken"）
  /// 对于 Cookie 缺失场景必填
  final String? cookieKey;

  /// 推荐的登录 URL（可选）
  final String? loginUrl;

  /// 错误消息（用于日志和调试）
  final String message;

  /// 认证失败类型
  final AuthFailureType failureType;

  /// API 返回的认证错误码（例如 4005）
  /// 对于 Token 过期场景使用
  final int? authErrorCode;

  /// API 返回的认证错误消息（例如 "认证失败"）
  /// 对于 Token 过期场景使用
  final String? authErrorMessage;

  /// Cookie 缺失场景的构造函数
  NeedsLoginException({
    required this.bookSourceName,
    required this.bookSourceUrl,
    required String this.domain,
    required String this.cookieKey,
    this.loginUrl,
    required this.message,
  }) : failureType = AuthFailureType.cookieMissing,
       authErrorCode = null,
       authErrorMessage = null;

  /// A parsed sign-in page does not identify any specific missing cookie.
  NeedsLoginException.loginPage({
    required this.bookSourceName,
    required this.bookSourceUrl,
    this.loginUrl,
  }) : message = '章节正文需要登录',
       failureType = AuthFailureType.other,
       domain = null,
       cookieKey = null,
       authErrorCode = null,
       authErrorMessage = null;

  /// Token 过期场景的构造函数
  NeedsLoginException.tokenExpired({
    required this.bookSourceName,
    required this.bookSourceUrl,
    required this.authErrorCode,
    required this.authErrorMessage,
    this.loginUrl,
    required this.message,
  }) : failureType = AuthFailureType.tokenExpired,
       domain = null,
       cookieKey = null;

  /// 是否为 Token 过期
  bool get isTokenExpired => failureType == AuthFailureType.tokenExpired;

  /// 是否为 Cookie 缺失
  bool get isCookieMissing => failureType == AuthFailureType.cookieMissing;

  /// 获取用户友好的错误描述
  String get userFriendlyMessage {
    switch (failureType) {
      case AuthFailureType.tokenExpired:
        return '书源 Token 已过期，请更新书源配置';
      case AuthFailureType.cookieMissing:
        return '需要登录后才能访问';
      case AuthFailureType.other:
        return '认证失败，请重新登录';
    }
  }

  @override
  String toString() {
    final buffer = StringBuffer('NeedsLoginException: $message\n');
    buffer.writeln('  书源: $bookSourceName ($bookSourceUrl)');
    buffer.writeln('  失败类型: ${failureType.name}');

    if (domain != null) {
      buffer.writeln('  域名: $domain');
    }
    if (cookieKey != null) {
      buffer.writeln('  缺失的 Cookie: $cookieKey');
    }
    if (authErrorCode != null) {
      buffer.writeln('  错误码: $authErrorCode');
    }
    if (authErrorMessage != null) {
      buffer.writeln('  错误消息: $authErrorMessage');
    }
    buffer.writeln('  推荐登录 URL: ${loginUrl ?? "未提供"}');

    return buffer.toString();
  }
}
