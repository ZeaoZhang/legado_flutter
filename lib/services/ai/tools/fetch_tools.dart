import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:langchain/langchain.dart';
import 'package:legado_ios/apis/network/auto_webview_client.dart';
import 'package:legado_ios/apis/network/cloudflare_detector.dart';
import 'package:legado_ios/utils/logger.dart';

/// 网页获取工具集
///
/// 封装 HTTP 和 WebView 两种获取方式，供 Agent 使用
class FetchTools {
  final AutoWebViewClient? _webViewClient;
  final Dio _dio;

  /// 页面缓存
  final Map<String, CachedPageData> _pageCache = {};

  /// 最大缓存大小
  static const int maxCacheSize = 50;

  /// 缓存过期时间
  static const Duration cacheExpiry = Duration(minutes: 5);

  FetchTools({AutoWebViewClient? webViewClient, Dio? dio})
    : _webViewClient = webViewClient,
      _dio = dio ?? Dio();

  /// 获取所有工具
  List<Tool> getTools() {
    return [
      _createFetchWebpageTool(),
      _createFetchWithWebViewTool(),
      _createSmartFetchTool(),
      _createGetCachedPageTool(),
      _createDetectCloudflare(),
    ];
  }

  /// 工具1: HTTP 获取网页
  Tool _createFetchWebpageTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'fetch_webpage',
      description: '''使用 HTTP 请求获取网页内容。

输入: {"url": "网页URL", "headers": {"可选请求头"}, "charset": "编码(可选)"}
输出: 网页 HTML 内容（已清理 script/style，最大 20000 字符）

适用场景:
- 静态页面
- 服务端渲染的页面
- 不需要 JS 渲染的页面

注意: 如果页面需要 JS 渲染，请使用 fetch_with_webview''',
      func: _fetchWebpage,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '要获取的网页 URL'},
          'headers': {'type': 'object', 'description': '可选的请求头'},
          'charset': {'type': 'string', 'description': '页面编码，如 utf-8, gbk'},
        },
        'required': ['url'],
      },
    );
  }

  /// 工具2: WebView 获取网页
  Tool _createFetchWithWebViewTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'fetch_with_webview',
      description: '''使用 WebView 获取网页内容（支持 JS 渲染）。

输入: {"url": "网页URL", "waitTime": 等待时间(毫秒), "js": "可选执行的JS"}
输出: 渲染后的网页 HTML 内容

适用场景:
- SPA 单页应用
- 需要 JS 渲染的页面
- 有 Cloudflare 等反爬虫保护的页面

注意: WebView 获取较慢，优先尝试 HTTP 请求''',
      func: _fetchWithWebView,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '要获取的网页 URL'},
          'waitTime': {
            'type': 'integer',
            'description': '等待 JS 渲染的时间（毫秒），默认 3000',
          },
          'js': {'type': 'string', 'description': '页面加载后执行的 JavaScript 代码'},
        },
        'required': ['url'],
      },
    );
  }

  /// 工具3: 智能获取（自动选择 HTTP 或 WebView）
  Tool _createSmartFetchTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'smart_fetch',
      description: '''智能获取网页内容，自动选择最佳方式。

输入: {"url": "网页URL", "forceWebView": false}
输出: 网页 HTML 内容

工作流程:
1. 先尝试 HTTP 请求
2. 如果检测到 Cloudflare 或内容为空，自动切换到 WebView
3. 自动缓存结果

推荐使用此工具，除非明确知道需要特定方式''',
      func: _smartFetch,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '要获取的网页 URL'},
          'forceWebView': {'type': 'boolean', 'description': '是否强制使用 WebView'},
        },
        'required': ['url'],
      },
    );
  }

  /// 工具4: 获取缓存的页面
  Tool _createGetCachedPageTool() {
    return Tool.fromFunction<String, String>(
      name: 'get_cached_page',
      description: '''获取已缓存的页面内容。

输入: 页面 URL
输出: 缓存的 HTML 内容，或"页面未缓存"

用途: 避免重复请求，获取之前获取过的页面''',
      func: _getCachedPage,
      getInputFromJson: (json) => json['url'] as String,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'url': {'type': 'string', 'description': '页面 URL'},
        },
        'required': ['url'],
      },
    );
  }

  /// 工具5: 检测 Cloudflare
  Tool _createDetectCloudflare() {
    return Tool.fromFunction<String, String>(
      name: 'detect_cloudflare',
      description: '''检测页面是否有 Cloudflare 保护。

输入: 页面 URL 或 HTML 内容
输出: 检测结果 JSON''',
      func: _detectCloudflare,
      getInputFromJson: (json) => json['input'] as String,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'input': {'type': 'string', 'description': '页面 URL 或 HTML 内容'},
        },
        'required': ['input'],
      },
    );
  }

  // ============ 工具实现 ============

  /// HTTP 获取网页
  Future<String> _fetchWebpage(Map<String, dynamic> input) async {
    final url = input['url'] as String;
    final headers = input['headers'] as Map<String, dynamic>?;
    final charset = input['charset'] as String?;

    try {
      AppLogger.instance.info('[FetchTools] HTTP 获取: $url');

      // 规范化 URL
      final normalizedUrl = _normalizeUrl(url);

      // 检查缓存
      final cached = _getFromCache(normalizedUrl);
      if (cached != null) {
        return '(来自缓存) ${_formatResult(cached.html, normalizedUrl)}';
      }

      // 发起请求
      final response = await _dio.get(
        normalizedUrl,
        options: Options(
          headers: {
            'User-Agent':
                'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15',
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
            ...?headers?.map((k, v) => MapEntry(k, v.toString())),
          },
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (status) => status != null && status < 400,
        ),
      );

      var html = response.data?.toString() ?? '';

      // 处理编码
      if (charset != null && charset.toLowerCase() != 'utf-8') {
        // 注意：Dio 默认已处理编码，这里只是标记
        AppLogger.instance.info('[FetchTools] 页面编码: $charset');
      }

      // 检测 Cloudflare
      if (CloudflareDetector.isChallengePage(html, response.statusCode)) {
        return '检测到 Cloudflare 保护，请使用 fetch_with_webview 或 smart_fetch';
      }

      // 缓存结果
      _addToCache(normalizedUrl, html, usedWebView: false);

      return _formatResult(html, normalizedUrl);
    } catch (e) {
      AppLogger.instance.error('[FetchTools] HTTP 获取失败: $url', e);
      return '获取失败: $e';
    }
  }

  /// WebView 获取网页
  Future<String> _fetchWithWebView(Map<String, dynamic> input) async {
    final url = input['url'] as String;
    // waitTime 和 js 参数暂未使用，保留用于未来扩展
    // final waitTime = input['waitTime'] as int? ?? 3000;
    // final js = input['js'] as String?;

    try {
      AppLogger.instance.info('[FetchTools] WebView 获取: $url');

      final normalizedUrl = _normalizeUrl(url);

      // 检查缓存（WebView 结果也缓存）
      final cached = _getFromCache(normalizedUrl);
      if (cached != null && cached.usedWebView) {
        return '(来自缓存) ${_formatResult(cached.html, normalizedUrl)}';
      }

      if (_webViewClient == null) {
        // 如果没有 WebView 客户端，尝试使用简单的 HTTP 请求
        return 'WebView 不可用，尝试使用 fetch_webpage';
      }

      // 使用 AutoWebViewClient 的智能获取
      final response = await _webViewClient.smartFetch(
        normalizedUrl,
        forceWebView: true,
      );

      if (response.body != null && response.errorMessage == null) {
        final html = response.body ?? '';
        _addToCache(normalizedUrl, html, usedWebView: true);
        return _formatResult(html, normalizedUrl);
      } else {
        return 'WebView 获取失败: ${response.errorMessage ?? "未知错误"}';
      }
    } catch (e) {
      AppLogger.instance.error('[FetchTools] WebView 获取失败: $url', e);
      return 'WebView 获取失败: $e';
    }
  }

  /// 智能获取
  Future<String> _smartFetch(Map<String, dynamic> input) async {
    final url = input['url'] as String;
    final forceWebView = input['forceWebView'] as bool? ?? false;

    final normalizedUrl = _normalizeUrl(url);

    // 检查缓存
    final cached = _getFromCache(normalizedUrl);
    if (cached != null) {
      return '(来自缓存) ${_formatResult(cached.html, normalizedUrl)}';
    }

    if (forceWebView) {
      return _fetchWithWebView({'url': url});
    }

    // 先尝试 HTTP
    final httpResult = await _fetchWebpage({'url': url});

    // 检查是否需要 WebView
    if (httpResult.contains('Cloudflare 保护') ||
        httpResult.contains('获取失败') ||
        _isEmptyPage(httpResult)) {
      AppLogger.instance.info('[FetchTools] HTTP 失败，切换到 WebView');
      return _fetchWithWebView({'url': url});
    }

    return httpResult;
  }

  /// 获取缓存页面
  Future<String> _getCachedPage(String url) async {
    final normalizedUrl = _normalizeUrl(url);
    final cached = _getFromCache(normalizedUrl);

    if (cached != null) {
      return cached.html;
    }

    return '页面未缓存，请先使用 fetch_webpage 或 smart_fetch 获取';
  }

  /// 检测 Cloudflare
  Future<String> _detectCloudflare(String input) async {
    String html;

    if (input.startsWith('http://') || input.startsWith('https://')) {
      // 输入是 URL，先获取页面
      final cached = _getFromCache(input);
      if (cached != null) {
        html = cached.html;
      } else {
        // 快速获取（不缓存）
        try {
          final response = await _dio.get(input);
          html = response.data?.toString() ?? '';
        } catch (e) {
          return jsonEncode({'error': '无法获取页面: $e'});
        }
      }
    } else {
      // 输入是 HTML
      html = input;
    }

    final isCloudflare = CloudflareDetector.isChallengePage(html, null);
    final rayId = CloudflareDetector.extractRayId(html);

    return jsonEncode({
      'isCloudflare': isCloudflare,
      'rayId': rayId,
      'needsWebView': isCloudflare,
      'suggestion': isCloudflare
          ? '检测到 Cloudflare 保护，请使用 fetch_with_webview 并等待验证通过'
          : '未检测到 Cloudflare',
    });
  }

  // ============ 辅助方法 ============

  /// 规范化 URL
  String _normalizeUrl(String url) {
    var normalized = url.trim();
    if (!normalized.startsWith('http://') &&
        !normalized.startsWith('https://')) {
      normalized = 'https://$normalized';
    }
    return normalized;
  }

  /// 格式化结果
  String _formatResult(String html, String url) {
    // 清理 HTML
    final cleaned = _cleanHtml(html);

    // 截取前 20000 字符
    final truncated = cleaned.length > 20000
        ? '${cleaned.substring(0, 20000)}\n\n[内容已截断，共 ${html.length} 字符]'
        : cleaned;

    return '获取成功。URL: $url\n页面长度: ${html.length} 字符\n\n$truncated';
  }

  /// 清理 HTML
  String _cleanHtml(String html) {
    return html
        .replaceAll(
          RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// 检查是否是空页面
  bool _isEmptyPage(String result) {
    if (result.contains('获取失败')) return true;

    // 提取实际内容长度
    final match = RegExp(r'页面长度: (\d+) 字符').firstMatch(result);
    if (match != null) {
      final length = int.tryParse(match.group(1) ?? '0') ?? 0;
      return length < 500; // 小于 500 字符认为是空页面
    }

    return false;
  }

  /// 添加到缓存
  void _addToCache(String url, String html, {bool usedWebView = false}) {
    // 限制缓存大小
    if (_pageCache.length >= maxCacheSize) {
      // 移除最旧的条目
      final oldestKey = _pageCache.entries
          .reduce(
            (a, b) => a.value.fetchTime.isBefore(b.value.fetchTime) ? a : b,
          )
          .key;
      _pageCache.remove(oldestKey);
    }

    _pageCache[url] = CachedPageData(
      url: url,
      html: html,
      fetchTime: DateTime.now(),
      usedWebView: usedWebView,
    );
  }

  /// 从缓存获取
  CachedPageData? _getFromCache(String url) {
    final cached = _pageCache[url];
    if (cached != null) {
      // 检查是否过期
      if (DateTime.now().difference(cached.fetchTime) < cacheExpiry) {
        return cached;
      } else {
        _pageCache.remove(url);
      }
    }
    return null;
  }

  /// 清除缓存
  void clearCache() {
    _pageCache.clear();
  }

  /// 获取缓存的 URL 列表
  List<String> get cachedUrls => _pageCache.keys.toList();
}

/// 缓存的页面数据
class CachedPageData {
  final String url;
  final String html;
  final DateTime fetchTime;
  final bool usedWebView;

  const CachedPageData({
    required this.url,
    required this.html,
    required this.fetchTime,
    required this.usedWebView,
  });
}
