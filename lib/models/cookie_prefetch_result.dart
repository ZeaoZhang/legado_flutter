/// Cookie 预取结果数据类
///
/// 用于表示 Cookie 预取检测的结构化结果，包含成功、需要登录、失败三种状态。
class CookiePrefetchResult {
  /// 预取是否成功
  final bool success;

  /// 是否需要用户登录
  final bool needsLogin;

  /// 需要登录的域名（例如 "qidian.com"）
  final String? domain;

  /// 缺失的 cookie 键名（例如 "_csrfToken"）
  final String? cookieKey;

  /// 推荐的登录 URL（可选）
  final String? loginUrl;

  /// 失败原因描述
  final String? reason;

  const CookiePrefetchResult({
    required this.success,
    required this.needsLogin,
    this.domain,
    this.cookieKey,
    this.loginUrl,
    this.reason,
  });

  /// 创建成功结果
  factory CookiePrefetchResult.success() {
    return const CookiePrefetchResult(success: true, needsLogin: false);
  }

  /// 创建需要登录结果
  factory CookiePrefetchResult.needsLogin({
    required String domain,
    required String cookieKey,
    String? loginUrl,
    String? reason,
  }) {
    return CookiePrefetchResult(
      success: false,
      needsLogin: true,
      domain: domain,
      cookieKey: cookieKey,
      loginUrl: loginUrl,
      reason: reason ?? 'Cookie "$cookieKey" is required for $domain',
    );
  }

  /// 创建失败结果
  factory CookiePrefetchResult.failed({required String reason}) {
    return CookiePrefetchResult(
      success: false,
      needsLogin: false,
      reason: reason,
    );
  }

  @override
  String toString() {
    if (success) {
      return 'CookiePrefetchResult.success()';
    } else if (needsLogin) {
      return 'CookiePrefetchResult.needsLogin(domain: $domain, cookieKey: $cookieKey, loginUrl: $loginUrl)';
    } else {
      return 'CookiePrefetchResult.failed(reason: $reason)';
    }
  }
}
