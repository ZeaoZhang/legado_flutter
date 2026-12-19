import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'package:legado_ios/models/rss_article.dart';

/// 返回 RSS 阅读页应该渲染的正文 HTML。
///
/// 对齐 Legado 语义：列表规则解析出的 ruleDescription 可以是可渲染内容；
/// 只有 content 不存在时，才回退使用 description。
String resolveRssReadableHtml(RssArticle article) {
  final content = article.content?.trim();
  if (content != null && content.isNotEmpty) return content;

  final description = article.description?.trim();
  if (description != null && description.isNotEmpty) return description;

  return '';
}

bool hasRssReadableHtml(RssArticle article) =>
    resolveRssReadableHtml(article).isNotEmpty;

bool isRssWebViewPlaybackHtml(String? html) {
  final trimmed = html?.trim();
  if (trimmed == null || trimmed.isEmpty) return false;

  final lowerHtml = trimmed.toLowerCase();
  final document = html_parser.parseFragment(trimmed);

  final hasDocumentWrapper =
      lowerHtml.contains('<!doctype html') || lowerHtml.contains('<html');
  final hasScript = document.querySelector('script') != null;
  final hasIframe = document.querySelector('iframe') != null;
  final hasVideo = document.querySelector('video') != null;
  final hasAudio = document.querySelector('audio') != null;
  final hasMediaMarker =
      hasIframe || hasVideo || hasAudio || _hasPlayerMarker(document);

  if (hasDocumentWrapper) {
    return hasScript && hasMediaMarker;
  }

  return hasScript && hasMediaMarker;
}

bool _hasPlayerMarker(dom.DocumentFragment document) {
  return document.querySelector('#MacPlayer') != null ||
      document.querySelector('.player-box') != null ||
      document.querySelector('.play_list') != null ||
      document.querySelector('[id*="player"]') != null ||
      document.querySelector('[class*="player"]') != null;
}
