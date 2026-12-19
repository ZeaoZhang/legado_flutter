import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';

/// RSS 智能分类检测服务
///
/// 自动检测网站类型并提取分类 URL：
/// - WordPress 博客：检测 `/category/` 链接
/// - 通用 CMS：检测导航栏中的分类链接
/// - 标准 RSS 分页：检测 `/feed/page/N/` 格式
///
/// 用于为标准 RSS 源自动生成 sortUrl 配置建议
class RssCategoryDetector {
  RssCategoryDetector({AdaptiveFetcher? fetcher})
    : _fetcher = fetcher ?? AdaptiveFetcher.instance;

  final AdaptiveFetcher _fetcher;

  /// 检测结果
  static const String typeWordPress = 'wordpress';
  static const String typeGenericCms = 'generic_cms';
  static const String typeStandardRss = 'standard_rss';
  static const String typeUnknown = 'unknown';

  /// 检测网站并提取分类信息
  ///
  /// [siteUrl] 网站 URL（如 https://example.com）
  ///
  /// 返回检测结果，包含网站类型和分类列表
  Future<CategoryDetectionResult> detect(String siteUrl) async {
    AppLogger.instance.debug(
      '[RssCategoryDetector] Detecting categories for: $siteUrl',
    );

    try {
      // 规范化 URL
      final normalizedUrl = _normalizeUrl(siteUrl);
      final baseUri = Uri.parse(normalizedUrl);

      // 请求网站首页
      final fetchResult = await _fetcher.fetch(
        url: normalizedUrl,
        headers: {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
        },
      );

      final response = fetchResult.response;
      if (!response.isSuccess || response.statusCode >= 300) {
        final error = response.antiBotError ?? 'HTTP ${response.statusCode}';
        AppLogger.instance.debug('[RssCategoryDetector] $error');
        return CategoryDetectionResult(
          siteUrl: normalizedUrl,
          siteType: typeUnknown,
          categories: [],
          feedUrl: null,
          supportsPagination: false,
          error: error,
        );
      }

      final body = response.body ?? '';
      final document = html_parser.parse(body);

      // 1. 检测网站类型
      final siteType = _detectSiteType(document, body);

      // 2. 检测 RSS Feed URL
      final feedUrl = _detectFeedUrl(document, baseUri);

      // 3. 检测分页支持
      final supportsPagination = _detectPaginationSupport(siteType, body);

      // 4. 提取分类链接
      final categories = _extractCategories(document, baseUri, siteType);

      AppLogger.instance.debug(
        '[RssCategoryDetector] Detected: type=$siteType, categories=${categories.length}, feed=$feedUrl, pagination=$supportsPagination',
      );

      return CategoryDetectionResult(
        siteUrl: normalizedUrl,
        siteType: siteType,
        categories: categories,
        feedUrl: feedUrl,
        supportsPagination: supportsPagination,
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssCategoryDetector] Detection failed: $e',
        stackTrace,
      );
      return CategoryDetectionResult(
        siteUrl: siteUrl,
        siteType: typeUnknown,
        categories: [],
        feedUrl: null,
        supportsPagination: false,
        error: e.toString(),
      );
    }
  }

  /// 规范化 URL
  String _normalizeUrl(String url) {
    var normalized = url.trim();
    if (!normalized.startsWith('http://') &&
        !normalized.startsWith('https://')) {
      normalized = 'https://$normalized';
    }
    // 移除末尾斜杠
    if (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  /// 检测网站类型
  String _detectSiteType(dom.Document document, String body) {
    // 1. WordPress 特征检测
    if (_isWordPress(document, body)) {
      return typeWordPress;
    }

    // 2. 其他 CMS 特征检测
    if (_hasNavigationCategories(document)) {
      return typeGenericCms;
    }

    // 3. 检查是否有 RSS feed 链接
    final hasRssFeed = document
        .querySelectorAll(
          'link[type="application/rss+xml"], link[type="application/atom+xml"]',
        )
        .isNotEmpty;
    if (hasRssFeed) {
      return typeStandardRss;
    }

    return typeUnknown;
  }

  /// 检测是否为 WordPress
  bool _isWordPress(dom.Document document, String body) {
    // 1. 检查 meta generator
    final generator = document.querySelector('meta[name="generator"]');
    if (generator != null) {
      final content = generator.attributes['content']?.toLowerCase() ?? '';
      if (content.contains('wordpress')) {
        return true;
      }
    }

    // 2. 检查典型的 WordPress 路径
    final wpPaths = [
      '/wp-content/',
      '/wp-includes/',
      '/wp-json/',
      'wp-emoji-release.min.js',
    ];
    for (final path in wpPaths) {
      if (body.contains(path)) {
        return true;
      }
    }

    // 3. 检查 WordPress 特有的 CSS 类
    final wpClasses = ['wp-block', 'wp-post', 'wordpress'];
    for (final cls in wpClasses) {
      if (document.querySelector('.$cls') != null ||
          body.contains('class="$cls')) {
        return true;
      }
    }

    return false;
  }

  /// 检测是否有导航分类
  bool _hasNavigationCategories(dom.Document document) {
    // 检查 nav 元素或典型导航类名
    final navSelectors = [
      'nav',
      '.navigation',
      '.nav',
      '.menu',
      '#menu',
      '.categories',
      '.category-list',
    ];

    for (final selector in navSelectors) {
      final nav = document.querySelector(selector);
      if (nav != null) {
        final links = nav.querySelectorAll('a');
        if (links.length >= 3) {
          return true;
        }
      }
    }

    return false;
  }

  /// 检测 RSS Feed URL
  String? _detectFeedUrl(dom.Document document, Uri baseUri) {
    // 1. 检查 link 标签
    final feedLinks = document.querySelectorAll(
      'link[type="application/rss+xml"], link[type="application/atom+xml"]',
    );

    for (final link in feedLinks) {
      final href = link.attributes['href'];
      if (href != null && href.isNotEmpty) {
        return _resolveUrl(baseUri, href);
      }
    }

    // 2. 没有明确的 RSS link 标签，不返回未验证的候选 URL
    // 避免误导用户，让用户自行填写或验证 Feed URL
    return null;
  }

  /// 检测分页支持
  bool _detectPaginationSupport(String siteType, String body) {
    if (siteType == typeWordPress) {
      // WordPress 默认支持 /feed/page/N/ 格式
      return true;
    }

    // 检查页面中是否有分页元素
    final paginationPatterns = [
      r'page[/-]\d+',
      r'paged=\d+',
      r'/p/\d+',
      'class="pagination"',
      'class="page-numbers"',
    ];

    for (final pattern in paginationPatterns) {
      if (RegExp(pattern).hasMatch(body)) {
        return true;
      }
    }

    return false;
  }

  /// 提取分类链接
  List<DetectedCategory> _extractCategories(
    dom.Document document,
    Uri baseUri,
    String siteType,
  ) {
    final categories = <DetectedCategory>[];
    final seenUrls = <String>{};

    if (siteType == typeWordPress) {
      // WordPress 特定分类提取
      categories.addAll(
        _extractWordPressCategories(document, baseUri, seenUrls),
      );
    }

    // 通用分类提取
    categories.addAll(_extractGenericCategories(document, baseUri, seenUrls));

    // 限制数量，避免过多
    if (categories.length > 20) {
      return categories.sublist(0, 20);
    }

    return categories;
  }

  /// 提取 WordPress 分类
  List<DetectedCategory> _extractWordPressCategories(
    dom.Document document,
    Uri baseUri,
    Set<String> seenUrls,
  ) {
    final categories = <DetectedCategory>[];

    // 1. 分类链接（/category/xxx）
    final categoryLinks = document.querySelectorAll('a[href*="/category/"]');
    for (final link in categoryLinks) {
      final href = link.attributes['href'];
      final text = link.text.trim();

      if (href != null && href.isNotEmpty && text.isNotEmpty) {
        final fullUrl = _resolveUrl(baseUri, href);
        if (!seenUrls.contains(fullUrl) && _isValidCategoryUrl(fullUrl)) {
          seenUrls.add(fullUrl);

          // WordPress 分类 feed URL
          final feedUrl = fullUrl.endsWith('/')
              ? '${fullUrl}feed/'
              : '$fullUrl/feed/';

          categories.add(
            DetectedCategory(
              name: text,
              url: fullUrl,
              feedUrl: feedUrl,
              type: 'wordpress_category',
            ),
          );
        }
      }
    }

    // 2. 标签链接（/tag/xxx）
    final tagLinks = document.querySelectorAll('a[href*="/tag/"]');
    for (final link in tagLinks) {
      final href = link.attributes['href'];
      final text = link.text.trim();

      if (href != null && href.isNotEmpty && text.isNotEmpty) {
        final fullUrl = _resolveUrl(baseUri, href);
        if (!seenUrls.contains(fullUrl) && _isValidCategoryUrl(fullUrl)) {
          seenUrls.add(fullUrl);

          final feedUrl = fullUrl.endsWith('/')
              ? '${fullUrl}feed/'
              : '$fullUrl/feed/';

          categories.add(
            DetectedCategory(
              name: '标签: $text',
              url: fullUrl,
              feedUrl: feedUrl,
              type: 'wordpress_tag',
            ),
          );
        }
      }
    }

    return categories;
  }

  /// 提取通用分类
  List<DetectedCategory> _extractGenericCategories(
    dom.Document document,
    Uri baseUri,
    Set<String> seenUrls,
  ) {
    final categories = <DetectedCategory>[];

    // 在导航区域查找分类链接
    final navSelectors = [
      'nav a',
      '.navigation a',
      '.menu a',
      '.categories a',
      '.sidebar a',
      'header a',
    ];

    for (final selector in navSelectors) {
      final links = document.querySelectorAll(selector);
      for (final link in links) {
        final href = link.attributes['href'];
        final text = link.text.trim();

        if (href != null &&
            href.isNotEmpty &&
            text.isNotEmpty &&
            text.length < 30) {
          final fullUrl = _resolveUrl(baseUri, href);

          // 过滤无效链接
          if (seenUrls.contains(fullUrl) ||
              !_isValidCategoryUrl(fullUrl) ||
              _isExcludedUrl(fullUrl, baseUri)) {
            continue;
          }

          seenUrls.add(fullUrl);
          categories.add(
            DetectedCategory(
              name: text,
              url: fullUrl,
              feedUrl: null,
              type: 'generic',
            ),
          );
        }
      }
    }

    return categories;
  }

  /// 解析相对 URL
  String _resolveUrl(Uri baseUri, String href) {
    if (href.startsWith('http://') || href.startsWith('https://')) {
      return href;
    }

    try {
      return baseUri.resolve(href).toString();
    } catch (_) {
      return href;
    }
  }

  /// 检查是否为有效的分类 URL
  bool _isValidCategoryUrl(String url) {
    // 排除 javascript:、mailto:、#等
    if (url.startsWith('javascript:') ||
        url.startsWith('mailto:') ||
        url.startsWith('#') ||
        url.isEmpty) {
      return false;
    }

    // 必须是 http/https
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return false;
    }

    return true;
  }

  /// 检查是否为应排除的 URL
  bool _isExcludedUrl(String url, Uri baseUri) {
    final lowerUrl = url.toLowerCase();

    // 排除常见非分类链接
    final excludePatterns = [
      '/wp-admin',
      '/wp-login',
      '/login',
      '/register',
      '/cart',
      '/checkout',
      '/account',
      '/search',
      '/contact',
      '/about',
      '/privacy',
      '/terms',
      '/feed',
      '/rss',
      '.xml',
      '.json',
      '.pdf',
      '.jpg',
      '.png',
      '.gif',
    ];

    for (final pattern in excludePatterns) {
      if (lowerUrl.contains(pattern)) {
        return true;
      }
    }

    // 排除外部链接
    try {
      final linkUri = Uri.parse(url);
      if (linkUri.host != baseUri.host) {
        return true;
      }
    } catch (_) {
      return true;
    }

    return false;
  }
}

/// 分类检测结果
class CategoryDetectionResult {
  /// 网站 URL
  final String siteUrl;

  /// 网站类型
  final String siteType;

  /// 检测到的分类列表
  final List<DetectedCategory> categories;

  /// RSS Feed URL
  final String? feedUrl;

  /// 是否支持分页
  final bool supportsPagination;

  /// 错误信息（如果有）
  final String? error;

  const CategoryDetectionResult({
    required this.siteUrl,
    required this.siteType,
    required this.categories,
    this.feedUrl,
    this.supportsPagination = false,
    this.error,
  });

  String categoryUrl(DetectedCategory category) {
    final url = category.feedUrl ?? category.url;
    if (!supportsPagination || !isWordPress) return url;
    return url.contains('/feed')
        ? url.replaceFirst('/feed', '/feed/page/{{page}}')
        : '$url/feed/page/{{page}}/';
  }

  /// 是否成功检测
  bool get isSuccess => error == null;

  /// 是否为 WordPress
  bool get isWordPress => siteType == RssCategoryDetector.typeWordPress;

  /// 转换为 JSON
  Map<String, dynamic> toJson() => {
    'siteUrl': siteUrl,
    'siteType': siteType,
    'categories': categories.map((c) => c.toJson()).toList(),
    'feedUrl': feedUrl,
    'supportsPagination': supportsPagination,
    'error': error,
  };

  @override
  String toString() =>
      'CategoryDetectionResult(siteType: $siteType, categories: ${categories.length}, feedUrl: $feedUrl)';
}

/// 检测到的分类
class DetectedCategory {
  /// 分类名称
  final String name;

  /// 分类页面 URL
  final String url;

  /// 分类 Feed URL（如果有）
  final String? feedUrl;

  /// 分类类型（wordpress_category、wordpress_tag、generic）
  final String type;

  const DetectedCategory({
    required this.name,
    required this.url,
    this.feedUrl,
    this.type = 'generic',
  });

  /// 转换为 JSON
  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'feedUrl': feedUrl,
    'type': type,
  };

  @override
  String toString() => 'DetectedCategory(name: $name, url: $url, type: $type)';
}
