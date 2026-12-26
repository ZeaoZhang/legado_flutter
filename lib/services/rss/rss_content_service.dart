import 'package:meta/meta.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/utils/network_utils.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/script/rss_rule_analyzer.dart';
import 'package:legado_ios/services/rss/readability_service.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/utils/rss_article_content_utils.dart';

/// RSS 正文抓取服务
///
/// 功能：
/// 1. 根据 ruleContent 规则，从文章链接页面提取正文
/// 2. 无规则时自动使用 Readability 算法提取正文
/// 3. 复用 RSS 解析时保存的变量（[RssArticle.variable]）
/// 4. 可选地把解析结果写回数据库，方便离线阅读
class RssContentService {
  RssContentService({
    RssRepository? rssRepository,
    ReadabilityService? readabilityService,
    AdaptiveFetcher? fetcher,
  }) : _fetcher = fetcher ?? AdaptiveFetcher.instance,
       _rssRepository =
           rssRepository ?? RssRepository(databaseService: DatabaseService()),
       _readabilityService = readabilityService ?? ReadabilityService();

  final AdaptiveFetcher _fetcher;
  final RssRepository _rssRepository;
  final ReadabilityService _readabilityService;
  final RssVideoExtractor _mediaExtractor = RssVideoExtractor();

  static const Duration _rssContentFetchTimeout = Duration(seconds: 15);

  /// 获取并（可选）缓存正文内容
  ///
  /// [cacheResult] 为 true 时会把正文写回数据库
  Future<RssArticle?> ensureArticleContent({
    required RssArticle article,
    required RssSource source,
    bool cacheResult = true,
  }) async {
    final content = await fetchContent(article: article, source: source);
    if (content == null || content.isEmpty) {
      return null;
    }

    final updated = article.copyWith(content: content);
    if (cacheResult) {
      await _rssRepository.insertOrUpdateArticle(updated);
    }
    return updated;
  }

  /// 仅获取正文字符串
  ///
  /// [useReadability] 是否在无规则或规则失败时使用 Readability 自动提取
  Future<String?> fetchContent({
    required RssArticle article,
    required RssSource source,
    bool useReadability = true,
  }) async {
    // 使用 NetworkUtils 解析 URL，确保与 RssParser 行为一致
    final targetUrl = NetworkUtils.getAbsoluteURL(article.origin, article.link);
    if (targetUrl.isEmpty) {
      AppLogger.instance.debug('[RssContentService] 文章链接为空: ${article.title}');
      return null;
    }
    AppLogger.instance.info(
      '[RssContentService] 获取 "${article.title}" 正文: $targetUrl',
    );

    final headers = _buildHeaders(source.header);

    // 使用 AdaptiveFetcher 发起请求（支持反爬和 Cookie 管理）
    AdaptiveFetchResult fetchResult;
    try {
      fetchResult = await _fetcher.fetch(
        url: targetUrl,
        headers: headers,
        timeout: _rssContentFetchTimeout,
        forceWebView: shouldForceWebViewFetchForRss(source),
        recordDomainFailures: false,
      );
    } on WebViewUnavailableException catch (e) {
      AppLogger.instance.warning(
        '[RssContentService] WebView 不可用，无法渲染正文: ${article.title}, $e',
      );
      rethrow;
    }
    final response = fetchResult.response;

    if (!response.isSuccess || response.statusCode >= 300) {
      throw Exception('正文请求失败: ${response.antiBotError ?? 'HTTP ${response.statusCode}'}');
    }

    final body = response.body ?? '';
    if (body.isEmpty) {
      AppLogger.instance.debug('[RssContentService] 正文页面为空: $targetUrl');
      return null;
    }

    final rule = source.ruleContent?.trim();

    // 1. 优先使用 ruleContent 规则提取
    if (rule != null && rule.isNotEmpty) {
      try {
        // 使用 RssArticle 扩展方法创建 RuleData，支持变量继承
        final ruleData = article.createRuleData();
        final analyzeRule = AnalyzeRule(ruleData: ruleData)
          ..setContent(body)
          ..setBaseUrl(targetUrl)
          ..setRedirectUrl(response.url);

        final result = await analyzeRule.getString(rule);
        if (isRssWebViewPlaybackHtml(result)) {
          AppLogger.instance.info(
            '[RssContentService] ruleContent 生成 WebView 播放页: ${article.title}',
          );
          return result.trim();
        }
        if (result.trim().isNotEmpty) {
          final sanitized = _sanitizeExtractedContent(
            result,
            source: source,
            baseUrl: targetUrl,
          );
          if (sanitized.isEmpty) {
            AppLogger.instance.info(
              '[RssContentService] ruleContent 结果为空（净化后）: ${article.title}',
            );
          } else {
            final merged = _mergeFeedMediaIfMissing(
              extractedHtml: sanitized,
              originalHtml: article.content ?? article.description,
              baseUrl: targetUrl,
            );
            AppLogger.instance.info(
              '[RssContentService] 使用 ruleContent 成功提取正文: ${article.title}',
            );
            return merged;
          }
        }
      } catch (e) {
        AppLogger.instance.info(
          '[RssContentService] ruleContent 提取失败: $e，尝试 Readability',
        );
      }
    }

    // 2. 无规则或规则失败时，使用 Readability 自动提取
    if (useReadability) {
      AppLogger.instance.info(
        '[RssContentService] 使用 Readability 自动提取正文: ${article.title}',
      );
      final readabilityResult = _readabilityService.parse(
        body,
        baseUrl: targetUrl,
      );
      if (readabilityResult.isSuccess) {
        final sanitized = _sanitizeExtractedContent(
          readabilityResult.content ?? '',
          source: source,
          baseUrl: targetUrl,
        );
        if (sanitized.isNotEmpty) {
          final merged = _mergeFeedMediaIfMissing(
            extractedHtml: sanitized,
            originalHtml: article.content ?? article.description,
            baseUrl: targetUrl,
          );
          AppLogger.instance.info(
            '[RssContentService] Readability 提取成功，文本长度: ${readabilityResult.textLength}',
          );
          return merged;
        }
        AppLogger.instance.info(
          '[RssContentService] Readability 结果为空（净化后）: ${article.title}',
        );
      }
    }

    // 3. 兜底：提取页面主体并净化，避免直接回退 WebView 广告页
    final fallbackContent = _extractFallbackContentFromBody(body);
    if (fallbackContent != null && fallbackContent.trim().isNotEmpty) {
      final sanitized = _sanitizeExtractedContent(
        fallbackContent,
        source: source,
        baseUrl: targetUrl,
      );
      if (sanitized.isNotEmpty) {
        final merged = _mergeFeedMediaIfMissing(
          extractedHtml: sanitized,
          originalHtml: article.content ?? article.description,
          baseUrl: targetUrl,
        );
        AppLogger.instance.info(
          '[RssContentService] 使用兜底策略提取正文: ${article.title}',
        );
        return merged;
      }
    }

    // 已有短正文时，摘要不是新抓取的内容。返回空让阅读器保留原文，
    // 避免 ensureArticleContent 把摘要写回缓存覆盖它。
    if (article.content?.trim().isNotEmpty == true) return null;

    // 4. 最后兜底：使用 RSS 摘要而不是直接回退广告页
    final summaryFallback = article.description?.trim();
    if (summaryFallback != null && summaryFallback.isNotEmpty) {
      final sanitized = _sanitizeExtractedContent(
        summaryFallback,
        source: source,
        baseUrl: targetUrl,
      );
      if (sanitized.isNotEmpty) {
        final merged = _mergeFeedMediaIfMissing(
          extractedHtml: sanitized,
          originalHtml: article.content,
          baseUrl: targetUrl,
        );
        AppLogger.instance.info(
          '[RssContentService] 使用 RSS 摘要兜底正文: ${article.title}',
        );
        return merged;
      }
    }

    AppLogger.instance.info('[RssContentService] 所有提取策略失败: ${article.title}');
    return null;
  }

  String _sanitizeExtractedContent(
    String htmlContent, {
    required RssSource source,
    required String baseUrl,
  }) {
    if (htmlContent.trim().isEmpty) return '';
    final fragment = html_parser.parseFragment(htmlContent);

    // 先移除常见广告/追踪容器，避免污染后续内容密度判断
    const adSelectors = <String>[
      '[id*="ad-"]',
      '[id*="ads"]',
      '[class*="ad-"]',
      '[class*="ads"]',
      '[class*="advert"]',
      '[class*="sponsor"]',
      '[class*="promotion"]',
      '[class*="popup"]',
      '[class*="tracker"]',
      '[class*="newsletter"]',
      '[class*="subscribe"]',
      '[class*="subscription"]',
      '[class*="related"]',
      '[class*="recommend"]',
      '[class*="outbrain"]',
      '[class*="taboola"]',
      '[class*="recirculation"]',
      '[data-testid*="ad"]',
      '[data-component*="newsletter"]',
      '[aria-label*="advert"]',
      'ins',
    ];
    for (final selector in adSelectors) {
      for (final element in fragment.querySelectorAll(selector)) {
        element.remove();
      }
    }

    final removeQueue = <dom.Element>[];
    final resourceTags = <String>{'img', 'video', 'audio', 'source', 'iframe'};
    final urlAttributes = <String>['src', 'href', 'data-src', 'poster'];

    for (final element in fragment.querySelectorAll('*')) {
      final tag = (element.localName ?? '').toLowerCase();
      final classAndId = _combinedElementHints(element);
      final style = (element.attributes['style'] ?? '').toLowerCase();

      if (_shouldRemoveTag(tag) || _isLikelyAdContainer(classAndId)) {
        removeQueue.add(element);
        continue;
      }

      if ((style.contains('position:fixed') ||
              style.contains('position: fixed') ||
              style.contains('position:sticky') ||
              style.contains('position: sticky')) &&
          element.text.trim().length < 220 &&
          element.querySelectorAll('img,video,audio,iframe').isEmpty) {
        removeQueue.add(element);
        continue;
      }

      // 清理事件属性与常见追踪属性
      for (final attr in element.attributes.keys.toList()) {
        final lowerAttr = attr.toString().toLowerCase();
        if (lowerAttr.startsWith('on') ||
            lowerAttr == 'ping' ||
            lowerAttr.startsWith('data-track') ||
            lowerAttr.startsWith('data-ad')) {
          element.attributes.remove(attr);
        }
      }

      for (final attr in urlAttributes) {
        final raw = element.attributes[attr];
        if (raw == null || raw.trim().isEmpty) continue;

        final resolved = _resolveUrl(raw, baseUrl);
        if (resolved.isEmpty) {
          if (resourceTags.contains(tag) && attr != 'href') {
            removeQueue.add(element);
            break;
          }
          continue;
        }

        // 白黑名单只作用于资源标签，正文内普通链接不做硬删除
        if (resourceTags.contains(tag) &&
            !RssContentFilter.shouldFilterUrl(resolved, source)) {
          removeQueue.add(element);
          break;
        }

        if (attr == 'data-src') {
          element.attributes['src'] = resolved;
          element.attributes.remove('data-src');
        } else {
          element.attributes[attr] = resolved;
        }
      }
    }

    for (final element in removeQueue.toSet()) {
      element.remove();
    }

    return fragment.outerHtml.trim();
  }

  bool _shouldRemoveTag(String tag) {
    return tag == 'script' ||
        tag == 'style' ||
        tag == 'noscript' ||
        tag == 'template' ||
        tag == 'nav' ||
        tag == 'aside' ||
        tag == 'footer' ||
        tag == 'header' ||
        tag == 'form' ||
        tag == 'button' ||
        tag == 'input' ||
        tag == 'select' ||
        tag == 'textarea' ||
        tag == 'dialog';
  }

  bool _isLikelyAdContainer(String classAndId) {
    if (classAndId.trim().isEmpty) return false;
    final pattern = RegExp(
      r'(^|[\s_-])(ad|ads|advert|sponsor|promo|promotion|popup|tracker|newsletter|subscribe|subscription|related|recommend|recommended|outbrain|taboola|recirculation|paywall|share|social)([\s_-]|$)',
      caseSensitive: false,
    );
    return pattern.hasMatch(classAndId);
  }

  String _combinedElementHints(dom.Element element) {
    final parts = <String>[
      element.id,
      element.className,
      element.attributes['data-testid'] ?? '',
      element.attributes['data-component'] ?? '',
      element.attributes['aria-label'] ?? '',
      element.attributes['role'] ?? '',
    ];
    return parts
        .where((part) => part.trim().isNotEmpty)
        .join(' ')
        .toLowerCase();
  }

  String _resolveUrl(String rawUrl, String baseUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return NetworkUtils.getAbsoluteURL(baseUrl, trimmed);
  }

  String _mergeFeedMediaIfMissing({
    required String extractedHtml,
    required String? originalHtml,
    required String baseUrl,
  }) {
    if (extractedHtml.trim().isEmpty ||
        originalHtml == null ||
        originalHtml.trim().isEmpty) {
      return extractedHtml;
    }

    final extractedFragment = html_parser.parseFragment(extractedHtml);
    final existingKeys = _collectMediaKeys(extractedFragment, baseUrl);
    final missingBlocks = _collectMissingMediaBlocks(
      originalHtml,
      baseUrl,
      existingKeys,
    );

    if (missingBlocks.isEmpty) {
      return extractedHtml;
    }

    return '${missingBlocks.join('\n')}\n$extractedHtml';
  }

  Set<String> _collectMediaKeys(dom.DocumentFragment fragment, String baseUrl) {
    final keys = <String>{};
    final mediaItems = _mediaExtractor.extractMedia(
      fragment.outerHtml,
      baseUrl: baseUrl,
    );
    for (final item in mediaItems) {
      keys.add('${item.kind.name}|${item.url}');
    }
    return keys;
  }

  List<String> _collectMissingMediaBlocks(
    String htmlContent,
    String baseUrl,
    Set<String> existingKeys,
  ) {
    final blocks = <String>[];
    final mediaItems = _mediaExtractor.extractMedia(
      htmlContent,
      baseUrl: baseUrl,
    );
    for (final item in mediaItems) {
      final key = '${item.kind.name}|${item.url}';
      if (!existingKeys.add(key)) continue;
      final html = _buildMediaHtml(item);
      if (html != null && html.trim().isNotEmpty) {
        blocks.add(html);
      }
    }
    return blocks;
  }

  String? _buildMediaHtml(RssMediaItem item) {
    switch (item.kind) {
      case RssMediaKind.video:
        return '<video src="${item.url}" controls style="width:100%"></video>';
      case RssMediaKind.audio:
        return '<audio src="${item.url}" controls style="width:100%"></audio>';
      case RssMediaKind.iframe:
        return '<iframe src="${item.url}" style="width:100%;min-height:240px" frameborder="0" allowfullscreen></iframe>';
    }
  }

  String? _extractFallbackContentFromBody(String body) {
    final document = html_parser.parse(body);
    final candidates = <dom.Element>[
      ...document.querySelectorAll('article'),
      ...document.querySelectorAll('main'),
      ...document.querySelectorAll('[role="main"]'),
      ...document.querySelectorAll('.post-content'),
      ...document.querySelectorAll('.entry-content'),
      ...document.querySelectorAll('.article-content'),
      ...document.querySelectorAll('#content'),
    ];

    for (final candidate in candidates) {
      final text = candidate.text.trim();
      if (text.length >= 80) {
        return candidate.innerHtml;
      }
    }

    final bodyElement = document.body;
    if (bodyElement == null) return null;
    if (bodyElement.text.trim().length < 80) return null;
    return bodyElement.innerHtml;
  }

  /// 解析请求头
  /// 支持非标准JSON（单引号、无引号键名等）
  Map<String, String>? _buildHeaders(String? headerRaw) {
    if (headerRaw == null || headerRaw.trim().isEmpty) {
      return null;
    }

    final trimmed = headerRaw.trim();
    final decoded = LenientJsonDecoder.decode(trimmed);
    if (decoded is Map) {
      return decoded.map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      );
    }

    // Fallback: 按行解析 key: value 格式
    final fallback = <String, String>{};
    final lines = trimmed.split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final index = line.indexOf(':');
      if (index <= 0) continue;
      final key = line.substring(0, index).trim();
      final value = line.substring(index + 1).trim();
      if (key.isNotEmpty && value.isNotEmpty) {
        fallback[key] = value;
      }
    }
    return fallback.isEmpty ? null : fallback;
  }
}

/// 内容过滤工具类
class RssContentFilter {
  /// 检查 URL 是否应该被过滤
  ///
  /// 规则优先级：
  /// 1. 黑名单优先：匹配到黑名单则拦截
  /// 2. 白名单检查：有白名单时，必须匹配才通过
  /// 3. 默认通过
  static bool shouldFilterUrl(String url, RssSource source) {
    // 1. 黑名单检查
    if (source.contentBlacklist != null &&
        source.contentBlacklist!.isNotEmpty) {
      final blacklist = _parsePatterns(source.contentBlacklist!);
      for (final pattern in blacklist) {
        if (_matchPattern(url, pattern)) {
          AppLogger.instance.debug(
            '[RssContentFilter] URL 被黑名单拦截: $url (pattern: $pattern)',
          );
          return false; // 拦截
        }
      }
    }

    // 2. 白名单检查
    if (source.contentWhitelist != null &&
        source.contentWhitelist!.isNotEmpty) {
      final whitelist = _parsePatterns(source.contentWhitelist!);
      for (final pattern in whitelist) {
        if (_matchPattern(url, pattern)) {
          return true; // 白名单通过
        }
      }
      // 有白名单但不匹配，拦截
      AppLogger.instance.debug('[RssContentFilter] URL 不在白名单中: $url');
      return false;
    }

    // 3. 默认通过
    return true;
  }

  /// 解析规则字符串，支持逗号、换行分隔
  static List<String> _parsePatterns(String patternsStr) {
    return patternsStr
        .split(RegExp(r'[,\n]+'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
  }

  /// 模式匹配
  ///
  /// 支持：
  /// - 普通字符串包含匹配
  /// - `regex:` 前缀表示正则表达式
  static bool _matchPattern(String url, String pattern) {
    // 正则表达式匹配
    if (pattern.startsWith('regex:')) {
      try {
        final regex = RegExp(pattern.substring(6));
        return regex.hasMatch(url);
      } catch (e) {
        AppLogger.instance.error('[RssContentFilter] 正则表达式错误: $pattern', e);
        return false;
      }
    }

    // 普通字符串包含匹配
    return url.contains(pattern);
  }
}

@visibleForTesting
bool shouldForceWebViewFetchForRss(RssSource source) {
  return source.effectiveRenderMode == ContentRenderMode.webView;
}
