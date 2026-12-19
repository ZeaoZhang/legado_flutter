import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/utils/html_formatter.dart';
import 'package:legado_ios/utils/url_option_parser.dart';

/// 漫画图片请求信息
class MangaImageRequest {
  final String rawSrc;
  final String imageUrl;
  final Map<String, String>? httpHeaders;

  const MangaImageRequest({
    required this.rawSrc,
    required this.imageUrl,
    this.httpHeaders,
  });
}

class MangaContentSegment {
  final String? text;
  final MangaImageRequest? imageRequest;

  const MangaContentSegment.text(this.text) : imageRequest = null;
  const MangaContentSegment.image(this.imageRequest) : text = null;
}

/// 漫画正文 `<img>` 解析器
///
/// 目标：
/// - 提取图片 URL
/// - 解析 `URL,{...}` 选项中的 headers（如 Referer）
/// - 兼容历史缓存中不规范的 `<img src="...{"headers"...}">` 写法
class MangaImageParser {
  static final RegExp _imgTagPattern = RegExp(
    r'<img\b[^>]*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _srcAttrPattern = RegExp(
    r'\bsrc\s*=\s*',
    caseSensitive: false,
  );

  static List<MangaImageRequest> parse(String? content) {
    if (content == null || content.isEmpty) {
      return const <MangaImageRequest>[];
    }

    final requests = <MangaImageRequest>[];
    for (final match in _imgTagPattern.allMatches(content)) {
      final tag = match.group(0);
      if (tag == null || tag.isEmpty) continue;

      final rawSrc = _extractSrcFromTag(tag);
      if (rawSrc == null || rawSrc.isEmpty) continue;

      // src 中可能包含 &quot; 等实体，先解码再解析 URL options
      final normalizedSrc = HtmlFormatter.fullUnescape(rawSrc).trim();
      if (normalizedSrc.isEmpty) continue;

      final parsed = UrlOptionParser.parseUrlWithHeaders(normalizedSrc);
      final imageUrl = parsed.url.trim();
      if (imageUrl.isEmpty) continue;

      requests.add(
        MangaImageRequest(
          rawSrc: normalizedSrc,
          imageUrl: imageUrl,
          httpHeaders: parsed.headers,
        ),
      );
    }

    return requests;
  }

  static List<MangaContentSegment> parseContentSegments(String? content) {
    if (content == null || content.isEmpty) {
      return const <MangaContentSegment>[];
    }

    final segments = <MangaContentSegment>[];
    var cursor = 0;
    for (final match in _imgTagPattern.allMatches(content)) {
      final textBeforeImage = _toPlainText(
        content.substring(cursor, match.start),
      );
      if (textBeforeImage.trim().isNotEmpty) {
        segments.add(MangaContentSegment.text(textBeforeImage));
      }

      final imageTag = match.group(0);
      if (imageTag != null) {
        final requests = parse(imageTag);
        if (requests.isNotEmpty) {
          segments.add(MangaContentSegment.image(requests.first));
        }
      }
      cursor = match.end;
    }

    final trailingText = _toPlainText(content.substring(cursor));
    if (trailingText.trim().isNotEmpty) {
      segments.add(MangaContentSegment.text(trailingText));
    }
    if (segments.isEmpty) {
      final plainText = _toPlainText(content);
      if (plainText.trim().isNotEmpty) {
        segments.add(MangaContentSegment.text(plainText));
      }
    }
    return segments;
  }

  static String _toPlainText(String fragment) {
    final normalized = fragment
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</(?:p|div|li|h[1-6])\s*>', caseSensitive: false),
          '\n',
        );
    return html_parser.parseFragment(normalized).text ?? '';
  }

  static String? _extractSrcFromTag(String tag) {
    final srcMatch = _srcAttrPattern.firstMatch(tag);
    if (srcMatch == null) return null;

    var cursor = srcMatch.end;
    while (cursor < tag.length && _isWhitespace(tag.codeUnitAt(cursor))) {
      cursor++;
    }
    if (cursor >= tag.length) return null;

    final delimiter = tag[cursor];
    if (delimiter == "'") {
      final start = cursor + 1;
      final end = tag.indexOf("'", start);
      if (end <= start) return null;
      return tag.substring(start, end);
    }

    if (delimiter == '"') {
      final start = cursor + 1;
      final end = _findClosingDoubleQuote(tag, start);
      if (end <= start) return null;
      return tag.substring(start, end);
    }

    // 兼容无引号 src
    final start = cursor;
    var end = start;
    while (end < tag.length) {
      final code = tag.codeUnitAt(end);
      if (_isWhitespace(code) || code == 62 /* > */ ) {
        break;
      }
      end++;
    }
    if (end <= start) return null;
    return tag.substring(start, end);
  }

  static int _findClosingDoubleQuote(String tag, int start) {
    // 先找“真正结束 src 属性”的引号。
    // 兼容两类场景：
    // 1. 标准 HTML：<img src="..." alt="...">
    // 2. 历史不规范：src 内嵌 JSON（包含未转义双引号）
    var escaped = false;
    for (var i = start; i < tag.length; i++) {
      final code = tag.codeUnitAt(i);
      if (code == 92 /* \ */ && !escaped) {
        escaped = true;
        continue;
      }
      final isQuote = code == 34 /* " */ && !escaped;
      if (escaped) {
        escaped = false;
      }
      if (!isQuote) continue;

      var next = i + 1;
      while (next < tag.length && _isWhitespace(tag.codeUnitAt(next))) {
        next++;
      }
      if (next >= tag.length) {
        return i;
      }
      final nextCode = tag.codeUnitAt(next);
      if (nextCode == 62 /* > */ ) {
        return i;
      }
      if (nextCode == 47 /* / */ &&
          next + 1 < tag.length &&
          tag.codeUnitAt(next + 1) == 62 /* > */ ) {
        return i;
      }
      if (_looksLikeAttributeAssignment(tag.substring(next))) {
        return i;
      }
    }

    // 保底：取最后一个双引号
    return tag.lastIndexOf('"');
  }

  static bool _looksLikeAttributeAssignment(String text) {
    return RegExp(
      r'^[A-Za-z_:][A-Za-z0-9_:\-\.]*\s*=',
      caseSensitive: false,
    ).hasMatch(text);
  }

  static bool _isWhitespace(int codeUnit) {
    return codeUnit == 32 || // space
        codeUnit == 9 || // \t
        codeUnit == 10 || // \n
        codeUnit == 13; // \r
  }
}
