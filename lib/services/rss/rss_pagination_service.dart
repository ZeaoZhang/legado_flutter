import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';

/// RSS 分页抓取服务
///
/// 负责管理多页内容的顺序抓取流程，支持以下功能：
/// - 从 page=1 开始顺序抓取
/// - 自动终止（达到最大页数、ruleNextPage 为空、当前页无文章）
/// - 文章去重（基于 link 字段）
/// - 请求间隔控制（避免服务器限流）
///
/// 示例：
/// ```dart
/// final service = RssPaginationService();
/// final articles = await service.fetchMultiplePages(
///   source: rssSource,
///   urlTemplate: '/api/list?page={{page}}',
///   baseUrl: 'https://example.com',
///   maxPages: 10,
/// );
/// ```

/// 分页进度回调
///
/// [currentPage] 当前正在抓取的页码
/// [totalArticles] 目前已抓取的文章总数
typedef PaginationProgressCallback =
    void Function(int currentPage, int totalArticles);

/// 可注入的分页请求函数（用于测试或自定义网络层）
typedef RssPaginationFetchFn =
    Future<NetworkStrResponse> Function(
      String url, {
      Map<String, String>? headers,
    });

class RssPaginationService {
  RssPaginationService({
    RssTemplateEngine? templateEngine,
    RssPaginationFetchFn? fetcher,
  }) : _templateEngine = templateEngine ?? RssTemplateEngine(),
       _customFetcher = fetcher;

  final RssTemplateEngine _templateEngine;
  final RssPaginationFetchFn? _customFetcher;
  late final AdaptiveFetcher _fetcher = AdaptiveFetcher.instance;

  static const Duration _rssFetchTimeout = Duration(seconds: 15);

  /// 解析分页的第一页 URL
  ///
  /// - WordPress/Typecho 风格：.../page/{{page}}... 的第一页通常是去掉 /page/{{page}} 的 feed URL
  /// - 其他风格：直接用模板解析 page=1
  ///
  /// [urlTemplate] URL 模板（包含 {{page}} 占位符）
  /// [baseUrl] 基础 URL（用于相对路径解析）
  /// [sourceUrl] 源 URL（用于模板变量替换）
  String? _resolveFirstPageUrl({
    required String urlTemplate,
    required String baseUrl,
    required String sourceUrl,
  }) {
    // WordPress/Typecho 风格：/page/{{page}} 的第一页是去掉该部分
    if (urlTemplate.contains('/page/{{page}}')) {
      final firstPageTemplate = urlTemplate.replaceFirst('/page/{{page}}', '');
      // 如果模板变成空了或只剩 baseUrl，用模板引擎解析
      if (firstPageTemplate.isEmpty) {
        return baseUrl;
      }
      return _templateEngine.resolveTemplate(
        firstPageTemplate,
        baseUrl,
        sourceUrl,
        page: 1,
      );
    }

    // 其他风格：直接用模板解析 page=1
    return _templateEngine.resolveTemplate(
      urlTemplate,
      baseUrl,
      sourceUrl,
      page: 1,
    );
  }

  /// 顺序抓取多页内容
  ///
  /// 工作流程：
  /// 1. 从 page=1 开始抓取
  /// 2. 解析文章列表
  /// 3. 检查是否有下一页（通过 ruleNextPage）
  /// 4. 如果有下一页且未达到最大页数，继续抓取
  /// 5. 合并所有页的文章并返回
  ///
  /// [source] RSS 源配置
  /// [urlTemplate] URL 模板（包含 {{page}} 占位符）
  /// [baseUrl] 基础 URL
  /// [sortName] 排序名称（用于日志）
  /// [maxPages] 最大抓取页数（默认 10）
  /// [pageDelay] 页间延迟（默认 500ms）
  /// [onProgress] 进度回调（可选）
  ///
  /// 返回合并后的文章列表（已去重）
  Future<List<RssArticle>> fetchMultiplePages({
    required RssSource source,
    required String urlTemplate,
    required String baseUrl,
    required String sortName,
    int maxPages = 10,
    Duration pageDelay = const Duration(milliseconds: 500),
    PaginationProgressCallback? onProgress,
    void Function(bool succeeded)? onPageResult,
  }) async {
    AppLogger.instance.debug(
      '[RssPaginationService] Starting pagination fetch for $sortName (maxPages=$maxPages)',
    );

    // 重置分页状态，确保每次调用独立
    _resetState();

    final List<RssArticle> allArticles = [];
    int currentPage = 1;
    String? nextPageUrl;
    final hasNextPageRule = source.ruleNextPage?.isNotEmpty == true;

    while (currentPage <= maxPages) {
      AppLogger.instance.debug(
        '[RssPaginationService] Fetching page $currentPage...',
      );

      // 通知进度
      onProgress?.call(currentPage, allArticles.length);

      // 1. 确定本次请求的 URL
      // 对齐 Android Legado：优先使用 ruleNextPage 解析出的 nextUrl
      String? url;
      if (currentPage == 1) {
        // 第一页：从 urlTemplate 推导第一页 URL
        // 对于分类分页（如 /category/tech/feed/page/{{page}}），第一页应该是 /category/tech/feed
        url = _resolveFirstPageUrl(
          urlTemplate: urlTemplate,
          baseUrl: baseUrl,
          sourceUrl: source.sourceUrl,
        );
        AppLogger.instance.debug(
          '[RssPaginationService] Page 1: resolved firstPageUrl: $url',
        );
      } else if (nextPageUrl != null && nextPageUrl.isNotEmpty) {
        // 后续页：优先使用 ruleNextPage 解析出的 URL
        url = nextPageUrl;
        AppLogger.instance.debug(
          '[RssPaginationService] Using nextUrl from ruleNextPage: $url',
        );
      } else {
        // 无 nextUrl，降级使用 {{page}} 模板
        url = _templateEngine.resolveTemplate(
          urlTemplate,
          baseUrl,
          source.sourceUrl,
          page: currentPage,
        );
      }

      if (url == null) {
        onPageResult?.call(false);
        AppLogger.instance.debug(
          '[RssPaginationService] Failed to resolve URL for page $currentPage',
        );
        break;
      }

      // 2. 请求并解析
      final pageArticles = await _fetchPage(
        source: source,
        sortName: sortName,
        url: url,
        baseUrl: baseUrl,
      );

      onPageResult?.call(pageArticles != null);

      if (pageArticles == null) {
        AppLogger.instance.debug(
          '[RssPaginationService] Failed to fetch page $currentPage, stopping',
        );
        break;
      }

      // 3. 检查终止条件（在更新 _seenLinks 之前，确保新增比例计算正确）
      nextPageUrl = pageArticles.nextUrl;
      if (!_shouldContinueFetching(
        nextPageUrl,
        pageArticles.articles,
        currentPage,
        maxPages,
        hasNextPageRule: hasNextPageRule,
      )) {
        // 即使要停止，也要把当前页的文章加入结果
        final newArticles = pageArticles.articles.where(
          (a) => !_seenLinks.contains(a.link),
        );
        allArticles.addAll(newArticles);
        AppLogger.instance.debug(
          '[RssPaginationService] Stopping pagination fetch',
        );
        break;
      }

      // 4. 去重并添加到结果（在终止检查之后）
      final newArticles = pageArticles.articles.where(
        (a) => !_seenLinks.contains(a.link),
      );
      allArticles.addAll(newArticles);
      _seenLinks.addAll(newArticles.map((a) => a.link));

      AppLogger.instance.debug(
        '[RssPaginationService] Page $currentPage: ${pageArticles.articles.length} articles (${newArticles.length} new)',
      );

      // 5. 延迟后继续下一页
      if (currentPage < maxPages) {
        await Future.delayed(pageDelay);
      }
      currentPage++;
    }

    AppLogger.instance.debug(
      '[RssPaginationService] Completed pagination fetch: $currentPage pages, ${allArticles.length} total articles',
    );
    return allArticles;
  }

  /// 抓取单页内容
  ///
  /// [source] RSS 源配置
  /// [sortName] 排序名称
  /// [url] 完整 URL
  /// [baseUrl] 基础 URL
  ///
  /// 返回解析结果，失败时返回 null
  Future<RssParseResult?> _fetchPage({
    required RssSource source,
    required String sortName,
    required String url,
    required String baseUrl,
  }) async {
    try {
      // 解析完整 URL
      final fullUrl = resolveUrl(baseUrl, url);
      AppLogger.instance.debug('[RssPaginationService] Fetching: $fullUrl');

      // 解析 source.header 为 Map（JSON 格式）
      Map<String, String>? headers;
      if (source.header != null && source.header!.isNotEmpty) {
        try {
          final dynamic parsed = jsonDecode(source.header!);
          if (parsed is Map) {
            headers = parsed.map(
              (k, v) => MapEntry(k.toString(), v.toString()),
            );
          }
        } catch (e) {
          AppLogger.instance.debug(
            '[RssPaginationService] Failed to parse source.header: $e',
          );
        }
      }

      final response = await _fetch(fullUrl, headers: headers);

      if (!response.isSuccess || response.statusCode >= 300) {
        AppLogger.instance.debug(
          '[RssPaginationService] ${response.antiBotError ?? 'HTTP ${response.statusCode}'}',
        );
        return null;
      }

      // 解析内容
      final parseResult = await RssParser.parse(
        source: source,
        sortName: sortName,
        sortUrl: url,
        responseUrl: response.url,
        body: response.body ?? '',
      );

      return parseResult.hasParseFailure ? null : parseResult;
    } catch (e) {
      AppLogger.instance.debug(
        '[RssPaginationService] Error fetching page: $e',
      );
      return null;
    }
  }

  /// 发起单次请求（优先使用注入 fetcher，否则使用 AdaptiveFetcher）
  Future<NetworkStrResponse> _fetch(
    String url, {
    Map<String, String>? headers,
  }) async {
    if (_customFetcher != null) {
      return _customFetcher(url, headers: headers);
    }
    final fetchResult = await _fetcher.fetch(
      url: url,
      headers: headers,
      timeout: _rssFetchTimeout,
      recordDomainFailures: false,
    );
    return fetchResult.response;
  }

  /// 已抓取文章的链接集合（用于检测重复）
  final Set<String> _seenLinks = {};

  /// 上一页的文章链接集合（用于检测重复页）
  Set<String> _lastPageLinks = {};

  /// 连续空页计数
  int _emptyPageCount = 0;

  /// 最大连续空页数
  static const int _maxEmptyPages = 2;

  /// 重置分页状态（内部方法）
  void _resetState() {
    _seenLinks.clear();
    _lastPageLinks.clear();
    _emptyPageCount = 0;
  }

  /// 判断是否继续抓取下一页（内部方法）
  ///
  /// 终止条件：
  /// 1. 达到最大页数限制
  /// 2. 当前页没有文章（连续空页超过阈值）
  /// 3. 当前页与上一页内容完全重复（循环检测）
  /// 4. 新增文章比例过低（<10%，可能已接近尾页）
  /// 5. ruleNextPage 明确返回空（源配置了规则但解析结果为空）
  bool _shouldContinueFetching(
    String? nextPageUrl,
    List<RssArticle> currentPageArticles,
    int currentPage,
    int maxPages, {
    bool hasNextPageRule = false,
  }) {
    // 1. 达到最大页数限制
    if (currentPage >= maxPages) {
      AppLogger.instance.debug(
        '[RssPaginationService] Reached max pages limit ($maxPages)',
      );
      return false;
    }

    // 2. 当前页没有文章
    if (currentPageArticles.isEmpty) {
      _emptyPageCount++;
      AppLogger.instance.debug(
        '[RssPaginationService] No articles found on page $currentPage (empty count: $_emptyPageCount)',
      );
      // 允许少量空页（可能是临时问题）
      if (_emptyPageCount >= _maxEmptyPages) {
        AppLogger.instance.debug(
          '[RssPaginationService] Too many consecutive empty pages, stopping',
        );
        return false;
      }
      return true; // 继续尝试下一页
    }

    // 重置空页计数
    _emptyPageCount = 0;

    // 3. 检查是否与上一页完全重复（循环检测）
    final currentLinks = currentPageArticles.map((a) => a.link).toSet();
    if (_lastPageLinks.isNotEmpty &&
        currentLinks.difference(_lastPageLinks).isEmpty) {
      AppLogger.instance.debug(
        '[RssPaginationService] Page $currentPage is duplicate of previous page, stopping',
      );
      return false;
    }
    _lastPageLinks = currentLinks;

    // 4. 计算新增文章数（不在此处更新 _seenLinks，由主循环统一管理）
    final newArticles = currentPageArticles
        .where((a) => !_seenLinks.contains(a.link))
        .toList();
    final newCount = newArticles.length;
    final totalCount = currentPageArticles.length;

    // 5. 新增文章比例检查
    if (totalCount > 0) {
      final newRatio = newCount / totalCount;
      if (newRatio < 0.1 && currentPage > 1) {
        // 新增比例低于 10%，可能已接近尾页
        AppLogger.instance.debug(
          '[RssPaginationService] Low new article ratio ($newCount/$totalCount = ${(newRatio * 100).toStringAsFixed(1)}%), stopping',
        );
        return false;
      }
    }

    // 6. ruleNextPage 规则检查
    if (hasNextPageRule && (nextPageUrl == null || nextPageUrl.isEmpty)) {
      AppLogger.instance.debug(
        '[RssPaginationService] ruleNextPage returned empty, stopping',
      );
      return false;
    }

    AppLogger.instance.debug(
      '[RssPaginationService] Page $currentPage: $newCount new / $totalCount total articles, continuing',
    );

    return true;
  }

  /// 获取指定页的文章（单页模式）
  ///
  /// 用于分页导航，只获取单独一页的内容，不累积
  ///
  /// [source] RSS 源配置
  /// [urlTemplate] URL 模板（包含 {{page}} 占位符）
  /// [baseUrl] 基础 URL
  /// [page] 要获取的页码（1-based）
  /// [sortName] 排序名称（用于日志）
  ///
  /// 返回该页的文章列表，失败时返回 null
  Future<List<RssArticle>?> fetchSinglePage({
    required RssSource source,
    required String urlTemplate,
    required String baseUrl,
    required int page,
    required String sortName,
  }) async {
    AppLogger.instance.debug(
      '[RssPaginationService] fetchSinglePage: page=$page, template=$urlTemplate',
    );

    String? url;
    if (page == 1) {
      // 第一页：从 urlTemplate 推导第一页 URL
      url = _resolveFirstPageUrl(
        urlTemplate: urlTemplate,
        baseUrl: baseUrl,
        sourceUrl: source.sourceUrl,
      );
    } else {
      // 其他页使用模板
      url = _templateEngine.resolveTemplate(
        urlTemplate,
        baseUrl,
        source.sourceUrl,
        page: page,
      );
    }

    if (url == null) {
      AppLogger.instance.debug(
        '[RssPaginationService] fetchSinglePage: failed to resolve URL for page $page',
      );
      return null;
    }

    AppLogger.instance.debug(
      '[RssPaginationService] fetchSinglePage: fetching $url',
    );

    final result = await _fetchPage(
      source: source,
      sortName: sortName,
      url: url,
      baseUrl: baseUrl,
    );

    if (result == null) {
      return null;
    }

    // 设置文章的 origin
    final articles = result.articles.map((article) {
      return article.copyWith(
        origin: source.sourceUrl,
        sort: sortName,
        group: source.sourceGroup ?? '默认分组',
      );
    }).toList();

    AppLogger.instance.debug(
      '[RssPaginationService] fetchSinglePage: got ${articles.length} articles from page $page',
    );

    return articles;
  }

  /// 解析完整 URL
  ///
  /// [baseUrl] 基础 URL
  /// [path] 路径（可以是相对路径或绝对路径）
  ///
  /// 返回完整 URL
  @visibleForTesting
  String resolveUrl(String baseUrl, String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }

    final uri = Uri.parse(baseUrl);
    if (path.startsWith('/')) {
      return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}$path';
    } else {
      final basePath = uri.path.endsWith('/')
          ? uri.path.substring(0, uri.path.length - 1)
          : uri.path;
      return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}$basePath/$path';
    }
  }
}
