import 'package:html/parser.dart' as html_parser;

/// 将 RSS 摘要/正文 HTML 转成列表预览文本。
String stripRssHtmlForPreview(
  String? html, {
  int? maxLength,
  String emptyText = '无描述',
}) {
  final raw = html?.trim() ?? '';
  if (raw.isEmpty) return emptyText;

  final fragment = html_parser.parseFragment(raw);
  var text = fragment.text?.trim() ?? '';
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

  if (text.isEmpty) {
    final lower = raw.toLowerCase();
    if (lower.contains('<video') ||
        lower.contains('<audio') ||
        lower.contains('<iframe')) {
      text = '媒体内容';
    } else if (lower.contains('<img')) {
      text = '图文内容';
    }
  }

  if (text.isEmpty) return emptyText;
  if (maxLength == null || text.length <= maxLength) return text;
  return '${text.substring(0, maxLength)}...';
}
