import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/apis/network/request_cancellation.dart';
import 'package:legado_ios/utils/logger.dart';

/// 优化的日志拦截器
///
/// 功能：
/// 1. 截断过长的响应内容
/// 2. 只记录关键信息
/// 3. 避免日志文件过大
class OptimizedLogInterceptor extends Interceptor {
  /// 响应体最大长度（字符数）
  final int maxResponseLength;

  /// 是否记录请求头
  final bool logRequestHeaders;

  /// 是否记录响应头
  final bool logResponseHeaders;

  /// 是否记录请求体
  final bool logRequestBody;

  /// 是否记录响应体
  final bool logResponseBody;

  OptimizedLogInterceptor({
    this.maxResponseLength = 1000,
    this.logRequestHeaders = true,
    this.logResponseHeaders = false,
    this.logRequestBody = false,
    this.logResponseBody = false,
  });

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (kDebugMode) {
      AppLogger.instance.debug(
        '[HTTP Request] ${options.method} ${_truncateUrl(options.uri.toString())}',
      );

      if (logRequestHeaders && options.headers.isNotEmpty) {
        final importantHeaders = _extractImportantHeaders(options.headers);
        if (importantHeaders.isNotEmpty) {
          AppLogger.instance.debug('[Request Headers] $importantHeaders');
        }
      }

      if (logRequestBody && options.data != null) {
        final bodyStr = options.data.toString();
        final truncated = _truncate(bodyStr, 500);
        AppLogger.instance.debug('[Request Body] $truncated');
      }
    }

    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (kDebugMode) {
      final statusCode = response.statusCode ?? 0;
      final url = _truncateUrl(response.requestOptions.uri.toString());

      AppLogger.instance.debug(
        '[HTTP Response] $statusCode ${_getStatusEmoji(statusCode)} $url',
      );

      if (logResponseHeaders && response.headers.map.isNotEmpty) {
        final importantHeaders = _extractImportantResponseHeaders(
          response.headers.map,
        );
        if (importantHeaders.isNotEmpty) {
          AppLogger.instance.debug('[Response Headers] $importantHeaders');
        }
      }

      if (logResponseBody && response.data != null) {
        final bodyStr = response.data.toString();
        final truncated = _truncate(bodyStr, maxResponseLength);

        // 检测是否为 HTML
        if (bodyStr.contains('<html') || bodyStr.contains('<!DOCTYPE')) {
          AppLogger.instance.debug(
            '[Response Body] HTML 文档 (${bodyStr.length} 字符)',
          );

          // 只记录 title 和关键信息
          final title = _extractHtmlTitle(bodyStr);
          if (title != null) {
            AppLogger.instance.debug('[HTML Title] $title');
          }

          // 检测 Cloudflare
          if (bodyStr.contains('Just a moment') ||
              bodyStr.contains('challenge-platform')) {
            AppLogger.instance.warning('[Response] 检测到 Cloudflare 挑战页面');
          }
        } else {
          AppLogger.instance.debug('[Response Body] $truncated');
        }
      }
    }

    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (kDebugMode && !isExpectedRequestCancellation(err)) {
      final url = _truncateUrl(err.requestOptions.uri.toString());

      AppLogger.instance.error('[HTTP Error] ${err.type} $url', err.error);

      if (err.response != null) {
        AppLogger.instance.error(
          '[Error Response] ${err.response?.statusCode} ${err.response?.statusMessage}',
        );
      }
    }

    handler.next(err);
  }

  /// 截断字符串
  String _truncate(String text, int maxLength) {
    if (text.length <= maxLength) return text;
    return '${text.substring(0, maxLength)}... (共 ${text.length} 字符)';
  }

  /// 截断 URL（保留域名和路径前缀）
  String _truncateUrl(String url) {
    if (url.length <= 80) return url;

    try {
      final uri = Uri.parse(url);
      final domain = uri.host;
      final path = uri.path.length > 30
          ? '${uri.path.substring(0, 30)}...'
          : uri.path;
      return '$domain$path';
    } catch (e) {
      return '${url.substring(0, 80)}...';
    }
  }

  /// 提取重要的请求头
  Map<String, dynamic> _extractImportantHeaders(Map<String, dynamic> headers) {
    final important = <String, dynamic>{};
    final keys = [
      'User-Agent',
      'Cookie',
      'Referer',
      'Content-Type',
      'Authorization',
    ];

    for (final key in keys) {
      if (headers.containsKey(key)) {
        final value = headers[key].toString();
        // Cookie 和 Authorization 只显示前20个字符
        if (key == 'Cookie' || key == 'Authorization') {
          important[key] = value.length > 20
              ? '${value.substring(0, 20)}...'
              : value;
        } else {
          important[key] = value;
        }
      }
    }

    return important;
  }

  /// 提取重要的响应头
  Map<String, dynamic> _extractImportantResponseHeaders(
    Map<String, List<String>> headers,
  ) {
    final important = <String, dynamic>{};
    final keys = ['content-type', 'content-encoding', 'set-cookie', 'cf-ray'];

    for (final key in keys) {
      if (headers.containsKey(key)) {
        final value = headers[key]!;
        if (key == 'set-cookie') {
          important[key] = '${value.length} cookies';
        } else {
          important[key] = value.join(', ');
        }
      }
    }

    return important;
  }

  /// 提取 HTML 标题
  String? _extractHtmlTitle(String html) {
    final titleMatch = RegExp(
      r'<title>(.*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    return titleMatch?.group(1);
  }

  /// 根据状态码返回 emoji
  String _getStatusEmoji(int statusCode) {
    if (statusCode >= 200 && statusCode < 300) return '✅';
    if (statusCode >= 300 && statusCode < 400) return '🔀';
    if (statusCode >= 400 && statusCode < 500) return '❌';
    if (statusCode >= 500) return '🔥';
    return '❓';
  }
}
