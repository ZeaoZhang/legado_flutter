import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

/// Cloudflare 挑战检测器
///
/// 用于检测 HTTP 响应是否为 Cloudflare 人机验证页面
class CloudflareDetector {
  /// Cloudflare 挑战页面特征
  static const List<String> _challengeSignatures = [
    'Just a moment',
    'Enable JavaScript and cookies to continue',
    'checking your browser',
    'cf-browser-verification',
    'challenge-platform',
    '__cf_chl_opt',
    'cf_clearance',
    'ray ID',
  ];

  /// 检测是否为 Cloudflare 挑战页面
  ///
  /// [htmlContent] HTML 响应内容
  /// [statusCode] HTTP 状态码
  /// 返回：true 表示检测到 Cloudflare 挑战
  static bool isChallengePage(String htmlContent, int? statusCode) {
    // 状态码 403/503 是常见的 Cloudflare 挑战状态码

    // 检查内容特征
    int matchCount = 0;
    for (final signature in _challengeSignatures) {
      if (htmlContent.contains(signature)) {
        matchCount++;
      }
    }

    // 至少匹配2个特征才判定为 Cloudflare 挑战
    final isChallenge = matchCount >= 2;

    if (isChallenge && kDebugMode) {
      AppLogger.instance.warning(
        '[CloudflareDetector] 检测到 Cloudflare 挑战页面 (匹配 $matchCount 个特征, 状态码: $statusCode)',
      );
    }

    return isChallenge;
  }

  /// 检测是否为 Cloudflare Turnstile 挑战
  ///
  /// Turnstile 是 Cloudflare 的新型挑战系统
  static bool isTurnstileChallenge(String htmlContent) {
    return htmlContent.contains('turnstile') ||
        htmlContent.contains('cf-turnstile') ||
        htmlContent.contains('cf-challenge-response');
  }

  /// 检测是否为 Cloudflare WAF 拦截
  ///
  /// WAF (Web Application Firewall) 拦截通常返回 403
  static bool isWafBlock(String htmlContent, int? statusCode) {
    return statusCode == 403 &&
        (htmlContent.contains('cloudflare') ||
            htmlContent.contains('error 1020'));
  }

  /// 从 HTML 中提取 Cloudflare Ray ID
  ///
  /// Ray ID 用于追踪和报告问题
  static String? extractRayId(String htmlContent) {
    // 尝试多种模式提取 Ray ID
    final patterns = [
      RegExp(r'ray\s*ID[:\s]+([a-z0-9]+)', caseSensitive: false),
      RegExp(r'cloudflare-ray-id["\s:]+([a-z0-9]+)', caseSensitive: false),
      RegExp(r'cf-ray["\s:]+([a-z0-9]+)', caseSensitive: false),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(htmlContent);
      if (match != null && match.groupCount >= 1) {
        return match.group(1);
      }
    }

    return null;
  }

  /// 生成友好的错误消息
  static String generateErrorMessage({
    required String url,
    String? rayId,
    bool includeHint = true,
  }) {
    final buffer = StringBuffer();
    buffer.writeln('检测到 Cloudflare 人机验证');
    buffer.writeln('网站: $url');

    if (rayId != null) {
      buffer.writeln('Ray ID: $rayId');
    }

    if (includeHint) {
      buffer.writeln();
      buffer.writeln('提示:');
      buffer.writeln('1. 该网站启用了 Cloudflare Bot Management');
      buffer.writeln('2. 需要通过浏览器验证才能访问');
      buffer.writeln('3. 请尝试使用 WebView 模式');
    }

    return buffer.toString();
  }
}
