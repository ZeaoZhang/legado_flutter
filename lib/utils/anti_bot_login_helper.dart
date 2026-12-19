import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/domain_utils.dart';

/// 反爬失败登录映射工具
///
/// 将 Cloudflare/WAF/登录验证 等可交互场景统一映射为 [NeedsLoginException]，
/// 供 UI 层复用现有“登录 -> 回填 Cookie -> 自动重试”链路。
class AntiBotLoginHelper {
  AntiBotLoginHelper._();

  /// 尝试从反爬错误中构建 [NeedsLoginException]
  ///
  /// 返回 `null` 表示当前错误不适合走交互登录流程（例如纯 jsRequired 占位页）。
  static NeedsLoginException? mapToNeedsLogin({
    required BookSource source,
    required String operation,
    String? antiBotError,
    String? fallbackError,
    String? requestUrl,
    String? responseUrl,
  }) {
    final antiBotText = antiBotError?.trim();
    final fallbackText = fallbackError?.trim();
    final messageText = antiBotText?.isNotEmpty == true
        ? antiBotText!
        : (fallbackText ?? '');
    if (messageText.isEmpty) {
      return null;
    }

    if (!_looksInteractiveChallenge(messageText)) {
      return null;
    }

    final domain = _resolveDomain(
      requestUrl: requestUrl,
      responseUrl: responseUrl,
      sourceUrl: source.bookSourceUrl,
    );
    if (domain == null || domain.isEmpty) {
      return null;
    }

    final loginUrl = _resolveLoginUrl(
      source: source,
      requestUrl: requestUrl,
      responseUrl: responseUrl,
      domain: domain,
    );

    return NeedsLoginException(
      bookSourceName: source.bookSourceName,
      bookSourceUrl: source.bookSourceUrl,
      domain: domain,
      cookieKey: _inferCookieKey(messageText),
      loginUrl: loginUrl,
      message: '$operation: $messageText',
    );
  }

  static bool _looksInteractiveChallenge(String message) {
    final lower = message.toLowerCase();

    // 纯 jsRequired 场景优先排除：该类问题通常是渲染时机/页面结构差异，不一定是登录验证
    final onlyJsRequired =
        (lower.contains('jsrequired') || lower.contains('javascript 渲染')) &&
        !lower.contains('cloudflare') &&
        !lower.contains('waf') &&
        !lower.contains('captcha') &&
        !lower.contains('turnstile') &&
        !lower.contains('login') &&
        !lower.contains('登录') &&
        !lower.contains('验证');
    if (onlyJsRequired) {
      return false;
    }

    const hardSignals = <String>[
      'cloudflare',
      'cf_clearance',
      'challenge',
      'turnstile',
      'captcha',
      'waf',
      'loginrequired',
      'need login',
      '反爬',
      '防护',
      '验证',
      '需要登录',
      '请先登录',
    ];

    for (final signal in hardSignals) {
      if (lower.contains(signal)) {
        return true;
      }
    }

    return false;
  }

  static String _inferCookieKey(String message) {
    final lower = message.toLowerCase();

    if (lower.contains('cloudflare') ||
        lower.contains('cf_') ||
        lower.contains('turnstile') ||
        lower.contains('captcha')) {
      return 'cf_clearance';
    }
    if (lower.contains('登录') || lower.contains('login')) {
      return 'session';
    }
    return 'session';
  }

  static String? _resolveDomain({
    required String? requestUrl,
    required String? responseUrl,
    required String sourceUrl,
  }) {
    final candidates = <String?>[requestUrl, responseUrl, sourceUrl];
    for (final candidate in candidates) {
      if (candidate == null || candidate.trim().isEmpty) continue;
      final normalized = candidate.split('\n').first.trim();
      if (normalized.isEmpty) continue;
      final extracted = DomainUtils.extractDomain(normalized);
      if (extracted != null && extracted.isNotEmpty) {
        return DomainUtils.normalizeDomain(extracted);
      }
    }
    return null;
  }

  static String _resolveLoginUrl({
    required BookSource source,
    required String? requestUrl,
    required String? responseUrl,
    required String domain,
  }) {
    final requestCandidate = _normalizeHttpUrl(requestUrl);
    if (requestCandidate != null) {
      return requestCandidate;
    }

    final responseCandidate = _normalizeHttpUrl(responseUrl);
    if (responseCandidate != null) {
      return responseCandidate;
    }

    final sourceLogin = source.loginUrl?.trim();
    final sourceLoginCandidate = _normalizeHttpUrl(sourceLogin);
    if (sourceLoginCandidate != null) {
      return sourceLoginCandidate;
    }

    return 'https://$domain';
  }

  static String? _normalizeHttpUrl(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final text = raw.split('\n').first.trim();
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    if ((uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return text;
    }
    return null;
  }
}
