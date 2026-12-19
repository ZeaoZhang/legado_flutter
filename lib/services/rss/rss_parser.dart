import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';

import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/script/rss_rule_analyzer.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/utils/network_utils.dart';
import 'package:xml/xml.dart' as xml;

/// Result returned by RSS parsing routines.
class RssParseResult {
  final List<RssArticle> articles;
  final String? nextUrl;

  final bool hasParseFailure;

  const RssParseResult({
    required this.articles,
    this.nextUrl,
    this.hasParseFailure = false,
  });
}

/// 轻量级容器，用于在规则执行阶段传递变量。
class RssRuleData implements RuleDataInterface {
  RssRuleData({Map<String, String>? initialVariables})
    : _variables = initialVariables == null
          ? <String, String>{}
          : Map<String, String>.from(initialVariables);

  final Map<String, String> _variables;

  @override
  String? getVariable(String key) => _variables[key];

  @override
  void putVariable(String key, String value) {
    if (value.isEmpty) {
      _variables.remove(key);
    } else {
      _variables[key] = value;
    }
  }

  @override
  Map<String, String> get variables => _variables;

  String? toJsonString() => _variables.isEmpty ? null : jsonEncode(_variables);
}

/// RSS parsing facade that supports both default (XML) and rule-based parsing.
class RssParser {
  const RssParser._();

  /// Parse the response body according to the rssSource definition.
  static Future<RssParseResult> parse({
    required RssSource source,
    required String sortName,
    required String sortUrl,
    required String responseUrl,
    required String body,
  }) async {
    if (source.ruleArticles == null || source.ruleArticles!.trim().isEmpty) {
      return _parseDefault(source: source, sortName: sortName, body: body);
    }

    return _parseByRule(
      source: source,
      sortName: sortName,
      sortUrl: sortUrl,
      responseUrl: responseUrl,
      body: body,
    );
  }

  static RssParseResult _parseDefault({
    required RssSource source,
    required String sortName,
    required String body,
  }) {
    final List<RssArticle> articles = <RssArticle>[];
    String? nextUrl;

    try {
      // 安全检查：拒绝包含 DOCTYPE/ENTITY 声明的 XML（防止 XXE 攻击）
      final upperBody = body.toUpperCase();
      if (upperBody.contains('<!DOCTYPE') || upperBody.contains('<!ENTITY')) {
        AppLogger.instance.warning(
          '[RssParser] 检测到 DOCTYPE/ENTITY 声明，拒绝解析（安全考虑）',
        );
        return RssParseResult(articles: articles, hasParseFailure: true);
      }

      final document = xml.XmlDocument.parse(body);
      final Iterable<xml.XmlElement> itemNodes =
          document.findAllElements('item').isNotEmpty
          ? document.findAllElements('item')
          : document.findAllElements('entry');

      for (final node in itemNodes) {
        final title = _extractText(node, ['title']);
        if (title == null || title.trim().isEmpty) {
          continue;
        }

        final rawLink = _extractLink(node);
        if (rawLink == null || rawLink.isEmpty) {
          continue;
        }
        final link = NetworkUtils.getAbsoluteURL(source.sourceUrl, rawLink);

        String description =
            _extractText(node, ['description', 'summary']) ??
            _extractMediaSummary(node) ??
            '';
        String content =
            _extractText(node, ['content:encoded', 'content']) ?? '';
        final pubDate = _extractText(node, [
          'pubDate',
          'updated',
          'published',
          'dc:date',
        ]);

        final baseMediaUrl = link.isEmpty ? source.sourceUrl : link;
        String? image = _extractEnclosure(node);
        if (image == null || image.isEmpty) {
          image =
              _extractImageFromHtml(content) ??
              _extractImageFromHtml(description);
        }
        if (image != null && image.isNotEmpty) {
          image = NetworkUtils.getAbsoluteURL(baseMediaUrl, image);
        }

        // 提取视频/音频 enclosure 并追加到 content
        final mediaHtml = _extractMediaEnclosuresHtml(
          node,
          baseUrl: baseMediaUrl,
        );
        if (mediaHtml.isNotEmpty) {
          if (content.trim().isNotEmpty) {
            content = '$mediaHtml$content';
          } else if (description.trim().isNotEmpty) {
            // Media attached to a summary must not make it look like full text.
            description = '$mediaHtml$description';
          } else {
            content = mediaHtml;
          }
        }

        // pubDate 空白归一为 null
        final trimmedPubDate = pubDate?.trim();
        final normalizedPubDate =
            (trimmedPubDate == null || trimmedPubDate.isEmpty)
            ? null
            : trimmedPubDate;

        articles.add(
          RssArticle(
            origin: source.sourceUrl,
            sort: sortName,
            title: title.trim(),
            order: 0,
            link: link,
            pubDate: normalizedPubDate,
            description: description.trim().isEmpty ? null : description.trim(),
            content: content.trim().isEmpty ? null : content.trim(),
            image: image,
            group: source.sourceGroup ?? '默认分组',
            variable: null,
          ),
        );
      }

      // Atom feeds may provide <link rel="next"> for pagination.
      nextUrl = document
          .findAllElements('link')
          .where((element) => element.getAttribute('rel') == 'next')
          .map((element) => element.getAttribute('href'))
          .firstWhere(
            (value) => value != null && value.isNotEmpty,
            orElse: () => null,
          );
    } catch (e) {
      AppLogger.instance.debug('[RssParser] Default parsing failed: $e');
      return RssParseResult(articles: articles, hasParseFailure: true);
    }

    return RssParseResult(articles: articles, nextUrl: nextUrl);
  }

  static Future<RssParseResult> _parseByRule({
    required RssSource source,
    required String sortName,
    required String sortUrl,
    required String responseUrl,
    required String body,
  }) async {
    AppLogger.instance.debug(
      '[RssParser] _parseByRule: starting parse for ${source.sourceName}',
    );
    AppLogger.instance.debug(
      '[RssParser] _parseByRule: ruleArticles = ${source.ruleArticles}',
    );
    AppLogger.instance.debug(
      '[RssParser] _parseByRule: body length = ${body.length}',
    );

    bool reverseArticles = false;
    String ruleArticles = source.ruleArticles ?? '';
    if (ruleArticles.startsWith('-')) {
      reverseArticles = true;
      ruleArticles = ruleArticles.substring(1);
    }

    final RssRuleData listRuleData = RssRuleData();
    final AnalyzeRule listAnalyzer = AnalyzeRule(ruleData: listRuleData)
      ..setContent(body)
      ..setBaseUrl(sortUrl)
      ..setRedirectUrl(responseUrl);

    final List<dynamic> elements = await listAnalyzer.getElements(ruleArticles);

    AppLogger.instance.debug(
      '[RssParser] _parseByRule: found ${elements.length} elements matching ruleArticles',
    );

    String? nextUrl;
    if (source.ruleNextPage != null && source.ruleNextPage!.isNotEmpty) {
      try {
        if (source.ruleNextPage!.toUpperCase() == 'PAGE') {
          nextUrl = sortUrl;
        } else {
          final String rawNext = await listAnalyzer.getString(
            source.ruleNextPage,
          );
          if (rawNext.isNotEmpty) {
            nextUrl = NetworkUtils.getAbsoluteURL(sortUrl, rawNext);
          }
        }
      } catch (e) {
        AppLogger.instance.debug('[RssParser] Failed to resolve next page: $e');
      }
    }

    final List<RssArticle> articles = <RssArticle>[];
    // 列表阶段的 @put 变量，需要在条目解析时继承
    final Map<String, String>? inheritedVariables =
        listRuleData.variables.isEmpty
        ? null
        : Map<String, String>.from(listRuleData.variables);

    AppLogger.instance.debug(
      '[RssParser] _parseByRule: processing ${elements.length} elements',
    );
    for (int i = 0; i < elements.length; i++) {
      final element = elements[i];
      final RssRuleData articleData = RssRuleData(
        initialVariables: inheritedVariables,
      );
      final AnalyzeRule itemAnalyzer = AnalyzeRule(ruleData: articleData)
        ..setContent(element)
        ..setBaseUrl(sortUrl)
        ..setRedirectUrl(responseUrl);

      final String title = await itemAnalyzer.getString(source.ruleTitle);
      final String trimmedTitle = title.trim();
      if (trimmedTitle.isEmpty || _isPollutedRuleText(trimmedTitle)) {
        AppLogger.instance.debug(
          '[RssParser] _parseByRule: element[$i] skipped - invalid title',
        );
        continue;
      }

      final String rawLink = await itemAnalyzer.getString(source.ruleLink);
      final String link = rawLink.isEmpty
          ? ''
          : NetworkUtils.getAbsoluteURL(source.sourceUrl, rawLink);
      if (link.isEmpty) {
        AppLogger.instance.debug(
          '[RssParser] _parseByRule: element[$i] skipped - empty link (title: $title)',
        );
        continue;
      }

      AppLogger.instance.debug(
        '[RssParser] _parseByRule: element[$i] parsed - title: $title, link: $link',
      );

      final String? pubDate = source.rulePubDate == null
          ? null
          : await itemAnalyzer.getString(source.rulePubDate);
      final String? description = source.ruleDescription == null
          ? null
          : await itemAnalyzer.getString(source.ruleDescription);
      final String? rawImage = source.ruleImage == null
          ? null
          : await itemAnalyzer.getString(source.ruleImage, isUrl: true);
      final String? image = _isValidRssImageUrl(rawImage)
          ? rawImage!.trim()
          : null;

      articles.add(
        RssArticle(
          origin: source.sourceUrl,
          sort: sortName,
          title: trimmedTitle,
          order: 0,
          link: link,
          pubDate: pubDate?.trim().isEmpty == true ? null : pubDate?.trim(),
          description: description?.trim().isEmpty == true
              ? null
              : description?.trim(),
          image: image,
          group: source.sourceGroup ?? '默认分组',
          variable: articleData.toJsonString(),
        ),
      );
    }

    final List<RssArticle> orderedArticles = reverseArticles
        ? articles.reversed.toList()
        : articles;
    AppLogger.instance.debug(
      '[RssParser] _parseByRule: completed - parsed ${orderedArticles.length} articles from ${elements.length} elements',
    );
    return RssParseResult(articles: orderedArticles, nextUrl: nextUrl);
  }

  static bool _isPollutedRuleText(String value) {
    final String trimmed = value.trim().toLowerCase();
    return trimmed.contains('loadbannerdirect(') ||
        trimmed.contains('loadbanner(') ||
        trimmed.contains('function(') ||
        trimmed.contains('function ') ||
        trimmed.contains('<script') ||
        trimmed == '[object object]' ||
        trimmed == 'undefined' ||
        trimmed == 'null';
  }

  static bool _isValidRssImageUrl(String? value) {
    if (value == null) {
      return false;
    }
    final String trimmed = value.trim();
    if (trimmed.isEmpty || _isPollutedRuleText(trimmed)) {
      return false;
    }
    final String lower = trimmed.toLowerCase();
    return lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('data:image/');
  }

  static String? _extractText(xml.XmlElement node, List<String> keys) {
    for (final key in keys) {
      final element = node.getElement(key);
      if (element != null) {
        return element.innerText;
      }
      // Atom feeds may use namespaces (e.g. content:encoded)
      final namespaced = node.findElements(key);
      if (namespaced.isNotEmpty) {
        return namespaced.first.innerText;
      }
    }
    return null;
  }

  static String? _extractLink(xml.XmlElement node) {
    for (final link in node.findElements('link')) {
      final rel = (link.getAttribute('rel') ?? '').trim().toLowerCase();
      if (rel.isNotEmpty && rel != 'alternate') continue;
      final value = (link.getAttribute('href') ?? link.innerText).trim();
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  static const _mediaRssNamespace = 'http://search.yahoo.com/mrss/';

  static Iterable<xml.XmlElement> _mediaElements(
    xml.XmlElement node,
    String name,
  ) => node.childElements.where(
    (child) =>
        child.localName == name &&
        (child.namespaceUri == _mediaRssNamespace ||
            child.namespacePrefix == 'media'),
  );

  static String? _extractMediaSummary(xml.XmlElement node) {
    for (final container in [node, ..._mediaElements(node, 'group')]) {
      for (final description in _mediaElements(container, 'description')) {
        final text = description.innerText.trim();
        if (text.isNotEmpty) {
          return '<p>${const HtmlEscape(HtmlEscapeMode.element).convert(text)}</p>';
        }
      }
    }
    return null;
  }

  static String? _extractEnclosure(xml.XmlElement node) {
    for (final container in [node, ..._mediaElements(node, 'group')]) {
      for (final item in [
        ...container.findElements('enclosure'),
        ..._mediaElements(container, 'thumbnail'),
        ..._mediaElements(container, 'content'),
      ]) {
        final value = item.getAttribute('url')?.trim();
        if (value == null || value.isEmpty) continue;
        if (item.localName == 'thumbnail' ||
            (item.getAttribute('type') ?? '').toLowerCase().startsWith(
              'image/',
            ) ||
            (item.getAttribute('medium') ?? '').toLowerCase() == 'image') {
          return value;
        }
      }
    }
    return null;
  }

  static String _extractMediaEnclosuresHtml(
    xml.XmlElement node, {
    required String baseUrl,
  }) {
    final buffer = StringBuffer();
    final seen = <String>{};

    bool append(
      xml.XmlElement element, {
      bool player = false,
      String key = 'url',
    }) {
      final rawUrl =
          element.getAttribute(key) ??
          (key == 'href' ? element.getAttribute('url') : null);
      final url = normalizeRssMediaHttpUrl(rawUrl, baseUrl: baseUrl);
      if (url == null) return false;
      final type = (element.getAttribute('type') ?? '').trim().toLowerCase();
      final medium = (element.getAttribute('medium') ?? '')
          .trim()
          .toLowerCase();
      final tag = player ? 'iframe' : _inferMediaTag(url, type, medium);
      if (tag == null) return false;
      if (!seen.add('$tag|${url.toString()}')) return true;
      final escaped = const HtmlEscape(
        HtmlEscapeMode.attribute,
      ).convert(url.toString());
      if (player) {
        buffer.writeln(
          '<iframe data-rss-media-player="true" src="$escaped" style="width:100%;min-height:240px" frameborder="0" allowfullscreen></iframe>',
        );
      } else {
        buffer.writeln(
          '<$tag src="$escaped" controls style="width:100%"></$tag>',
        );
      }
      return true;
    }

    for (final content in _mediaElements(node, 'content')) {
      append(content);
    }
    for (final group in _mediaElements(node, 'group')) {
      // Grouped assets are variants of the same media. Prefer a declared default.
      final contents = _mediaElements(group, 'content').toList();
      for (final content in [
        ...contents.where(
          (e) => e.getAttribute('isDefault')?.toLowerCase() == 'true',
        ),
        ...contents,
      ]) {
        if (append(content)) break;
      }
      for (final player in _mediaElements(group, 'player')) {
        append(player, player: true);
      }
    }
    // Explicit Media RSS variants can be played first; the enclosure is still
    // available (some feeds publish a download endpoint as their enclosure).
    for (final enclosure in node.findElements('enclosure')) {
      append(enclosure);
    }
    for (final link in node.findElements('link')) {
      if (link.getAttribute('rel')?.trim().toLowerCase() == 'enclosure') {
        append(link, key: 'href');
      }
    }
    for (final player in _mediaElements(node, 'player')) {
      append(player, player: true);
    }

    return buffer.toString();
  }

  static String? _inferMediaTag(Uri url, String type, String medium) {
    if (type.startsWith('image/') || medium == 'image') return null;
    if (type.startsWith('audio/') || medium == 'audio') return 'audio';
    if (type.startsWith('video/') ||
        medium == 'video' ||
        type.contains('mpegurl') ||
        type.contains('dash+xml')) {
      return 'video';
    }
    final path = url.path.toLowerCase();
    if (RegExp(r'\.(mp4|m3u8|webm|mov|m4v|mkv|mpd)$').hasMatch(path)) {
      return 'video';
    }
    if (RegExp(r'\.(mp3|m4a|aac|ogg|opus|wav)$').hasMatch(path)) return 'audio';
    return null;
  }

  static String? _extractImageFromHtml(String? html) {
    if (html == null || html.isEmpty) {
      return null;
    }

    final RegExp patternImg = RegExp(
      r'''<img\s[^>]*src=["']([^"']+)["']''',
      caseSensitive: false,
    );
    final match = patternImg.firstMatch(html);
    if (match != null && match.groupCount >= 1) {
      return match.group(1);
    }
    return null;
  }
}
