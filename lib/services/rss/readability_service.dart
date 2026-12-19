import 'dart:math';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/utils/logger.dart';

/// 文章提取结果
class ReadabilityResult {
  /// 提取的标题
  final String? title;

  /// 提取的正文 HTML
  final String? content;

  /// 提取的纯文本摘要
  final String? excerpt;

  /// 作者信息
  final String? byline;

  /// 站点名称
  final String? siteName;

  /// 是否提取成功
  bool get isSuccess => content != null && content!.isNotEmpty;

  /// 正文文本长度
  int get textLength => _extractText(content ?? '').length;

  const ReadabilityResult({
    this.title,
    this.content,
    this.excerpt,
    this.byline,
    this.siteName,
  });

  const ReadabilityResult.empty()
    : title = null,
      content = null,
      excerpt = null,
      byline = null,
      siteName = null;

  /// 从 HTML 中提取纯文本
  static String _extractText(String html) {
    if (html.isEmpty) return '';
    try {
      final doc = html_parser.parseFragment(html);
      return doc.text ?? '';
    } catch (_) {
      return '';
    }
  }
}

/// Readability 自动正文提取服务
///
/// 基于 Mozilla Readability 算法的简化实现，用于从网页中自动提取正文内容。
/// 主要功能：
/// 1. 移除广告、导航、侧边栏等干扰元素
/// 2. 识别并提取主要内容区域
/// 3. 清理提取的内容，保留有用的 HTML 结构
class ReadabilityService {
  /// 最小正文字符数阈值
  final int minContentLength;

  /// 候选节点数量
  final int topCandidates;

  ReadabilityService({this.minContentLength = 100, this.topCandidates = 5});

  // 不太可能是正文的元素匹配模式
  static final RegExp _unlikelyPattern = RegExp(
    r'-ad-|ai2html|banner|breadcrumbs|combx|comment|community|cover-wrap|disqus|extra|footer|gdpr|header|legends|menu|related|remark|replies|rss|shoutbox|sidebar|skyscraper|social|sponsor|supplemental|ad-break|agegate|pagination|pager|popup|yom-remote|share|widget|nav|advertisement|newsletter|subscribe|subscription|recommended|recommendation|outbrain|taboola|recirculation|paywall',
    caseSensitive: false,
  );

  // 可能是正文的元素匹配模式
  static final RegExp _likelyPattern = RegExp(
    r'and|article|body|column|content|main|shadow|post|text|blog|story|entry',
    caseSensitive: false,
  );

  // 正向评分的 class/id 模式
  static final RegExp _positivePattern = RegExp(
    r'article|body|content|entry|hentry|h-entry|main|page|pagination|post|text|blog|story',
    caseSensitive: false,
  );

  // 负向评分的 class/id 模式
  static final RegExp _negativePattern = RegExp(
    r'hidden|^hid$|hid$|hid|^hid|banner|combx|comment|com-|contact|foot|footer|footnote|gdpr|masthead|media|meta|outbrain|promo|related|scroll|share|shoutbox|sidebar|skyscraper|sponsor|shopping|tags|tool|widget|nav|advertisement|ad-|newsletter|subscribe|subscription|recommended|recommendation|taboola|recirculation|paywall',
    caseSensitive: false,
  );

  // 需要移除的标签
  static const _tagsToRemove = [
    'script',
    'style',
    'noscript',
    // 'iframe', // 保留 iframe 以支持视频嵌入
    'form',
    'button',
    'input',
    'select',
    'textarea',
    'nav',
    'aside',
    'footer',
    'header',
    'dialog',
  ];

  // 需要评分的标签
  static const _tagsToScore = [
    'p',
    'pre',
    'td',
    'blockquote',
    'article',
    'section',
    'div',
  ];

  /// 从 HTML 字符串提取正文
  ///
  /// [html] 原始 HTML 内容
  /// [baseUrl] 基础 URL，用于处理相对链接
  ReadabilityResult parse(String html, {String? baseUrl}) {
    try {
      final document = html_parser.parse(html);
      return _parseDocument(document, baseUrl: baseUrl);
    } catch (e, st) {
      AppLogger.instance.error('[Readability] 解析失败', e, st);
      return const ReadabilityResult.empty();
    }
  }

  /// 解析 DOM 文档
  ReadabilityResult _parseDocument(dom.Document document, {String? baseUrl}) {
    // 1. 提取元数据
    final title = _extractTitle(document);
    final byline = _extractByline(document);
    final siteName = _extractSiteName(document);

    // 2. 预处理：移除无用元素
    _prepareDocument(document);

    // 3. 提取正文
    final content = _grabArticle(document, baseUrl: baseUrl);

    if (content == null || content.isEmpty) {
      return ReadabilityResult(
        title: title,
        byline: byline,
        siteName: siteName,
      );
    }

    // 4. 生成摘要
    final excerpt = _generateExcerpt(content);

    return ReadabilityResult(
      title: title,
      content: content,
      excerpt: excerpt,
      byline: byline,
      siteName: siteName,
    );
  }

  /// 提取标题
  String? _extractTitle(dom.Document document) {
    // 1. 优先使用 og:title
    final ogTitle = document.querySelector('meta[property="og:title"]');
    if (ogTitle != null) {
      final content = ogTitle.attributes['content']?.trim();
      if (content != null && content.isNotEmpty) return content;
    }

    // 2. 使用 twitter:title
    final twitterTitle = document.querySelector('meta[name="twitter:title"]');
    if (twitterTitle != null) {
      final content = twitterTitle.attributes['content']?.trim();
      if (content != null && content.isNotEmpty) return content;
    }

    // 3. 使用 <title> 标签
    final titleElement = document.querySelector('title');
    if (titleElement != null) {
      var title = titleElement.text.trim();
      // 移除网站名称后缀（如 " - 网站名"）
      title = title.replaceAll(RegExp(r'\s*[\|\-–—]\s*[^|\-–—]+$'), '').trim();
      if (title.isNotEmpty) return title;
    }

    // 4. 使用 h1
    final h1 = document.querySelector('h1');
    if (h1 != null) {
      final text = h1.text.trim();
      if (text.isNotEmpty) return text;
    }

    return null;
  }

  /// 提取作者信息
  String? _extractByline(dom.Document document) {
    // 1. 使用 meta author
    final metaAuthor = document.querySelector('meta[name="author"]');
    if (metaAuthor != null) {
      final content = metaAuthor.attributes['content']?.trim();
      if (content != null && content.isNotEmpty) return content;
    }

    // 2. 使用 article:author
    final articleAuthor = document.querySelector(
      'meta[property="article:author"]',
    );
    if (articleAuthor != null) {
      final content = articleAuthor.attributes['content']?.trim();
      if (content != null && content.isNotEmpty) return content;
    }

    // 3. 查找 byline 类元素
    final bylineSelectors = [
      '.byline',
      '.author',
      '[rel="author"]',
      '[itemprop="author"]',
      '.post-author',
      '.entry-author',
    ];

    for (final selector in bylineSelectors) {
      final element = document.querySelector(selector);
      if (element != null) {
        final text = element.text.trim();
        if (text.isNotEmpty && text.length < 100) return text;
      }
    }

    return null;
  }

  /// 提取站点名称
  String? _extractSiteName(dom.Document document) {
    final ogSiteName = document.querySelector('meta[property="og:site_name"]');
    if (ogSiteName != null) {
      return ogSiteName.attributes['content']?.trim();
    }
    return null;
  }

  /// 预处理文档：移除无用元素
  void _prepareDocument(dom.Document document) {
    // 移除指定标签
    for (final tag in _tagsToRemove) {
      document.querySelectorAll(tag).forEach((e) => e.remove());
    }

    // 移除隐藏元素
    document.querySelectorAll('[hidden]').forEach((e) => e.remove());
    document
        .querySelectorAll('[style*="display:none"], [style*="display: none"]')
        .forEach((e) => e.remove());
    document
        .querySelectorAll(
          '[style*="visibility:hidden"], [style*="visibility: hidden"]',
        )
        .forEach((e) => e.remove());

    // 移除注释广告等
    document
        .querySelectorAll(
          '.ad, .ads, .advertisement, .newsletter, .subscribe, .subscription, .related, .related-stories, .recommended, .recommendation, .outbrain, .taboola, .recirculation',
        )
        .forEach((e) {
          e.remove();
        });
    document
        .querySelectorAll(
          '[data-testid*="ad"], [data-component*="newsletter"], [aria-label*="advert"]',
        )
        .forEach((e) => e.remove());
  }

  /// 提取正文内容
  String? _grabArticle(dom.Document document, {String? baseUrl}) {
    final body = document.body;
    if (body == null) return null;

    // 1. 尝试使用语义化标签
    final article = _findSemanticContent(document);
    if (article != null) {
      final cleaned = _cleanArticle(article, baseUrl: baseUrl);
      final text = _getInnerText(cleaned);
      if (text.length >= minContentLength) {
        return cleaned.innerHtml;
      }
    }

    // 2. 使用评分算法找到最佳候选
    final candidates = _scoreCandidates(body);
    if (candidates.isEmpty) return null;

    // 选择得分最高的候选
    candidates.sort((a, b) => b.value.compareTo(a.value));
    final topCandidate = candidates.first.key;

    // 清理并返回
    final cleaned = _cleanArticle(topCandidate, baseUrl: baseUrl);
    final text = _getInnerText(cleaned);
    if (text.length >= minContentLength) {
      return cleaned.innerHtml;
    }

    return null;
  }

  /// 尝试找到语义化的内容容器
  dom.Element? _findSemanticContent(dom.Document document) {
    // 优先查找 article 标签
    final articles = document.querySelectorAll('article');
    if (articles.length == 1) {
      return articles.first;
    }

    // 查找 main 标签
    final main = document.querySelector('main');
    if (main != null) {
      return main;
    }

    // 查找 role="main"
    final roleMain = document.querySelector('[role="main"]');
    if (roleMain != null) {
      return roleMain;
    }

    // 查找常见的内容类名
    final contentSelectors = [
      '.post-content',
      '.entry-content',
      '.article-content',
      '.article-body',
      '.post-body',
      '.content-body',
      '#content',
      '.content',
      '#article',
      '.article',
    ];

    for (final selector in contentSelectors) {
      final element = document.querySelector(selector);
      if (element != null) {
        final text = _getInnerText(element);
        if (text.length >= minContentLength) {
          return element;
        }
      }
    }

    return null;
  }

  /// 对候选元素评分
  List<MapEntry<dom.Element, double>> _scoreCandidates(dom.Element root) {
    final scores = <dom.Element, double>{};

    // 遍历所有可评分的元素
    for (final tag in _tagsToScore) {
      for (final element in root.querySelectorAll(tag)) {
        final text = _getInnerText(element);
        if (text.length < 25) continue;

        // 获取父元素和祖父元素
        final parent = element.parent;
        final grandParent = parent?.parent;

        if (parent == null) continue;

        // 初始化分数
        scores.putIfAbsent(parent, () => _initializeScore(parent));
        if (grandParent != null) {
          scores.putIfAbsent(grandParent, () => _initializeScore(grandParent));
        }

        // 计算内容分数
        var contentScore = 1.0;
        // 逗号数量加分
        contentScore += text.split(',').length;
        contentScore += text.split('，').length; // 中文逗号
        // 长度加分（每100字符1分，最多3分）
        contentScore += min(text.length / 100, 3).toDouble();

        // 分配分数给父元素
        scores[parent] = scores[parent]! + contentScore;

        // 祖父元素得一半分数
        if (grandParent != null) {
          scores[grandParent] = scores[grandParent]! + contentScore / 2;
        }
      }
    }

    // 根据链接密度调整分数
    final result = <MapEntry<dom.Element, double>>[];
    for (final entry in scores.entries) {
      final linkDensity = _getLinkDensity(entry.key);
      final adjustedScore = entry.value * (1 - linkDensity);
      if (adjustedScore > 0) {
        result.add(MapEntry(entry.key, adjustedScore));
      }
    }

    return result;
  }

  /// 初始化元素分数
  double _initializeScore(dom.Element element) {
    var score = 0.0;
    final tagName = element.localName?.toLowerCase() ?? '';

    // 根据标签类型加减分
    switch (tagName) {
      case 'article':
        score += 10;
        break;
      case 'section':
        score += 8;
        break;
      case 'div':
        score += 5;
        break;
      case 'pre':
      case 'blockquote':
      case 'td':
        score += 3;
        break;
      case 'form':
        score -= 3;
        break;
      case 'th':
        score -= 5;
        break;
    }

    // 根据 class 和 id 加减分
    final classAndId = '${element.className} ${element.id}'.toLowerCase();

    if (_positivePattern.hasMatch(classAndId)) {
      score += 25;
    }
    if (_negativePattern.hasMatch(classAndId)) {
      score -= 25;
    }

    return score;
  }

  /// 计算链接密度
  double _getLinkDensity(dom.Element element) {
    final textLength = _getInnerText(element).length;
    if (textLength == 0) return 1.0;

    var linkLength = 0;
    for (final link in element.querySelectorAll('a')) {
      linkLength += _getInnerText(link).length;
    }

    return linkLength / textLength;
  }

  /// 获取元素的纯文本内容
  String _getInnerText(dom.Element element) {
    return element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// 清理文章内容
  dom.Element _cleanArticle(dom.Element article, {String? baseUrl}) {
    // 克隆元素以避免修改原始 DOM
    final clone = article.clone(true);

    // 移除不需要的元素
    final toRemove = <dom.Element>[];

    for (final element in clone.querySelectorAll('*')) {
      final tagName = element.localName?.toLowerCase() ?? '';
      final classAndId = _combinedElementHints(element);

      // 检查是否应该移除
      var shouldRemove = false;

      // 移除特定标签
      if (_tagsToRemove.contains(tagName)) {
        shouldRemove = true;
      }

      // 移除匹配负向模式且不匹配正向模式的元素
      if (_unlikelyPattern.hasMatch(classAndId) &&
          !_likelyPattern.hasMatch(classAndId)) {
        shouldRemove = true;
      }

      final style = (element.attributes['style'] ?? '').toLowerCase();
      if (!shouldRemove &&
          (style.contains('position:fixed') ||
              style.contains('position: fixed') ||
              style.contains('position:sticky') ||
              style.contains('position: sticky'))) {
        final text = _getInnerText(element);
        final hasMedia = element
            .querySelectorAll('img,video,audio,iframe')
            .isNotEmpty;
        if (!hasMedia && text.length < 220) {
          shouldRemove = true;
        }
      }

      // 移除空元素（但保留 br、img 等）
      if (!shouldRemove &&
          ![
            'br',
            'img',
            'hr',
            'video',
            'audio',
            'iframe',
            'source',
          ].contains(tagName) &&
          element.text.trim().isEmpty &&
          element.querySelectorAll('img,video,audio,iframe').isEmpty) {
        shouldRemove = true;
      }

      if (shouldRemove) {
        toRemove.add(element);
      }
    }

    for (final element in toRemove) {
      element.remove();
    }

    // 处理相对 URL
    if (baseUrl != null) {
      _fixRelativeUrls(clone, baseUrl);
    }

    // 移除所有属性，只保留必要的
    for (final element in clone.querySelectorAll('*')) {
      final tagName = element.localName?.toLowerCase() ?? '';
      final allowedAttrs = <String>[];

      if (tagName == 'a') {
        allowedAttrs.addAll(['href', 'title']);
      } else if (tagName == 'img') {
        allowedAttrs.addAll(['src', 'alt', 'title', 'width', 'height']);
      } else if (tagName == 'video' || tagName == 'audio') {
        allowedAttrs.addAll([
          'src',
          'poster',
          'controls',
          'width',
          'height',
          'preload',
          'autoplay',
          'loop',
          'muted',
        ]);
      } else if (tagName == 'iframe') {
        allowedAttrs.addAll([
          'src',
          'width',
          'height',
          'frameborder',
          'allow',
          'allowfullscreen',
          'scrolling',
        ]);
      }

      final attrs = element.attributes.keys.toList();
      for (final attr in attrs) {
        if (!allowedAttrs.contains(attr.toString())) {
          element.attributes.remove(attr);
        }
      }
    }

    return clone;
  }

  String _combinedElementHints(dom.Element element) {
    final parts = <String>[
      element.className,
      element.id,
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

  /// 修复相对 URL
  void _fixRelativeUrls(dom.Element element, String baseUrl) {
    final base = Uri.tryParse(baseUrl);
    if (base == null) return;

    void fixAttribute(dom.Element target, String attr) {
      final raw = target.attributes[attr];
      if (raw == null || raw.trim().isEmpty) return;
      target.attributes[attr] = _resolveMaybeRelative(base, raw);
    }

    for (final node in element.querySelectorAll('a[href]')) {
      fixAttribute(node, 'href');
    }
    for (final node in element.querySelectorAll('img[src]')) {
      fixAttribute(node, 'src');
    }
    for (final node in element.querySelectorAll('video[src]')) {
      fixAttribute(node, 'src');
    }
    for (final node in element.querySelectorAll('video[poster]')) {
      fixAttribute(node, 'poster');
    }
    for (final node in element.querySelectorAll('audio[src]')) {
      fixAttribute(node, 'src');
    }
    for (final node in element.querySelectorAll('source[src]')) {
      fixAttribute(node, 'src');
    }
    for (final node in element.querySelectorAll('iframe[src]')) {
      fixAttribute(node, 'src');
    }
  }

  String _resolveMaybeRelative(Uri base, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return value;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    if (value.startsWith('//')) {
      return '${base.scheme}:$value';
    }
    return base.resolve(value).toString();
  }

  /// 生成摘要
  String _generateExcerpt(String html, {int maxLength = 200}) {
    try {
      final doc = html_parser.parseFragment(html);
      final text = doc.text?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
      if (text.length <= maxLength) return text;
      return '${text.substring(0, maxLength)}...';
    } catch (_) {
      return '';
    }
  }
}
