import 'package:legado_ios/models/rss_source.dart';
import 'package:xml/xml.dart';

/// OPML 导入导出服务
///
/// 主要用于 RSS 订阅列表在不同应用/平台之间的迁移与共享。
/// 支持常见 OPML 结构：
/// - outline 节点包含 `xmlUrl`/`xmlurl` 属性表示 RSS 地址
/// - 无 `xmlUrl` 的 outline 视为分组容器，递归解析其子节点
class OpmlService {
  /// 判断文本是否为有效的 OPML
  bool isValidOpml(String content) {
    try {
      final document = XmlDocument.parse(content);
      return document.rootElement.name.local.toLowerCase() == 'opml';
    } catch (_) {
      return false;
    }
  }

  /// 从 OPML 导入 RSS 源列表
  ///
  /// - 自动去重（按 `sourceUrl`）
  /// - 若 outline 处于分组容器下，会把分组名写入 `sourceGroup`
  List<RssSource> importFromOpml(String content) {
    final document = XmlDocument.parse(content);
    final root = document.rootElement;
    if (root.name.local.toLowerCase() != 'opml') {
      return const [];
    }

    final body = root
        .findElements('body')
        .cast<XmlElement?>()
        .firstWhere((e) => e != null, orElse: () => null);
    if (body == null) return const [];

    final results = <RssSource>[];
    final seenUrls = <String>{};

    void visitOutline(XmlElement outline, {String? currentGroup}) {
      final xmlUrl = _attr(outline, const ['xmlUrl', 'xmlurl'])?.trim();
      final title = _firstNonEmpty([
        _attr(outline, const ['title']),
        _attr(outline, const ['text']),
        _attr(outline, const ['name']),
      ]);

      if (xmlUrl != null && xmlUrl.isNotEmpty) {
        if (seenUrls.add(xmlUrl)) {
          results.add(
            RssSource(
              sourceUrl: xmlUrl,
              sourceName: (title ?? xmlUrl).trim(),
              sourceGroup: currentGroup?.trim().isEmpty ?? true
                  ? null
                  : currentGroup?.trim(),
            ),
          );
        }
        return;
      }

      final groupName = _firstNonEmpty([
        _attr(outline, const ['text']),
        _attr(outline, const ['title']),
      ]);
      final nextGroup = _firstNonEmpty([groupName, currentGroup]);

      for (final child in outline.findElements('outline')) {
        visitOutline(child, currentGroup: nextGroup);
      }
    }

    for (final outline in body.findElements('outline')) {
      visitOutline(outline, currentGroup: null);
    }

    return results;
  }

  /// 导出 RSS 源列表为 OPML 字符串
  ///
  /// 分组策略：
  /// - 若 `sourceGroup` 为空：放在 body 下的顶层 outline
  /// - 若 `sourceGroup` 不为空：以 `sourceGroup` 作为一个分组容器 outline
  String exportToOpml(List<RssSource> sources) {
    final builder = XmlBuilder();

    builder.processing('xml', 'version="1.0" encoding="UTF-8"');
    builder.element(
      'opml',
      attributes: {'version': '1.0'},
      nest: () {
        builder.element(
          'head',
          nest: () {
            builder.element('title', nest: 'Legado RSS 订阅列表');
            builder.element(
              'dateCreated',
              nest: DateTime.now().toIso8601String(),
            );
          },
        );

        builder.element(
          'body',
          nest: () {
            final grouped = <String?, List<RssSource>>{};
            for (final source in sources) {
              final group = source.sourceGroup?.trim();
              final key = (group == null || group.isEmpty) ? null : group;
              grouped.putIfAbsent(key, () => <RssSource>[]).add(source);
            }

            void writeSource(RssSource source) {
              final name = source.sourceName.trim().isEmpty
                  ? source.sourceUrl
                  : source.sourceName.trim();
              builder.element(
                'outline',
                attributes: {
                  'type': 'rss',
                  'text': name,
                  'title': name,
                  'xmlUrl': source.sourceUrl,
                },
              );
            }

            // 无分组的源放在顶层
            for (final source in grouped[null] ?? const <RssSource>[]) {
              writeSource(source);
            }

            // 分组源
            final groupNames =
                grouped.keys.where((k) => k != null).cast<String>().toList()
                  ..sort();
            for (final groupName in groupNames) {
              builder.element(
                'outline',
                attributes: {'text': groupName, 'title': groupName},
                nest: () {
                  final items = grouped[groupName] ?? const <RssSource>[];
                  for (final source in items) {
                    writeSource(source);
                  }
                },
              );
            }
          },
        );
      },
    );

    final document = builder.buildDocument();
    return document.toXmlString(pretty: true, indent: '  ');
  }

  String? _attr(XmlElement element, List<String> names) {
    for (final name in names) {
      final value = element.getAttribute(name);
      if (value != null) return value;
    }
    return null;
  }

  String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      final trimmed = value?.trim();
      if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }
}
