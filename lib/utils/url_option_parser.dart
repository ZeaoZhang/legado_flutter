import 'package:legado_ios/utils/lenient_json_decoder.dart';

/// URL 选项解析结果
class ParsedUrlOption {
  final String url;
  final Map<String, String>? headers;

  final Map<String, dynamic> options;

  const ParsedUrlOption({
    required this.url,
    this.headers,
    this.options = const {},
  });
}

/// URL 选项解析器
///
/// 用途：
/// - 从 Legado 书源的 URL 文本中提取 `,{...}` 形式的 options
/// - 当前仅暴露 `charset` 提取能力，用于发现页在缺省编码时复用 searchUrl 的编码
///
/// 设计原则：
/// - 只做“静态解析”，不执行任何规则（避免触发 java.ajax / WebView / 网络请求）
/// - 容错优先：允许 options 为 URL 编码或格式不完全规范
class UrlOptionParser {
  /// 解析 `URL,{...}` 结构，提取 URL 与 headers。
  ///
  /// 兼容场景：
  /// - `https://a.com/1.jpg,{"headers":{"Referer":"https://a.com/"}}`
  /// - `https://a.com/1.jpg,{"headers":"{\"Referer\":\"https://a.com/\"}"}`
  /// - `https://a.com/1.jpg,{'headers':{'Referer':'https://a.com/'}}`
  /// - `https://a.com/1.jpg,%7B%22headers%22:%7B%22Referer%22:%22https://a.com/%22%7D%7D`
  static ParsedUrlOption parseUrlWithHeaders(String rawUrlText) {
    final text = rawUrlText.trim();
    if (text.isEmpty) {
      return const ParsedUrlOption(url: '');
    }

    final jsonMatch = RegExp(
      r',\s*(\{[\s\S]*\})\s*$',
      caseSensitive: false,
    ).firstMatch(text);
    if (jsonMatch != null) {
      final urlPart = text.substring(0, jsonMatch.start).trim();
      final optionText = jsonMatch.group(1)?.trim() ?? '';
      return _parseWithOptionText(
        fallbackUrl: urlPart.isEmpty ? text : urlPart,
        optionText: optionText,
      );
    }

    final encodedMatch = RegExp(
      r',\s*(%7B[\s\S]*%7D)\s*$',
      caseSensitive: false,
    ).firstMatch(text);
    if (encodedMatch != null) {
      final urlPart = text.substring(0, encodedMatch.start).trim();
      final encodedOption = encodedMatch.group(1)?.trim() ?? '';
      final decodedOption = _safeDecodeComponent(encodedOption);
      return _parseWithOptionText(
        fallbackUrl: urlPart.isEmpty ? text : urlPart,
        optionText: decodedOption,
      );
    }

    return ParsedUrlOption(url: text);
  }

  static ParsedUrlOption _parseWithOptionText({
    required String fallbackUrl,
    required String optionText,
  }) {
    if (optionText.isEmpty) {
      return ParsedUrlOption(url: fallbackUrl);
    }
    final decoded = LenientJsonDecoder.decode(optionText);
    if (decoded is! Map) {
      return ParsedUrlOption(url: fallbackUrl);
    }
    final optionMap = <String, dynamic>{};
    for (final entry in decoded.entries) {
      optionMap[entry.key.toString()] = entry.value;
    }
    final headers =
        _normalizeHeaders(optionMap['headers']) ??
        _normalizeHeaders(optionMap['header']);
    return ParsedUrlOption(
      url: fallbackUrl,
      headers: headers,
      options: optionMap,
    );
  }

  static String _safeDecodeComponent(String text) {
    try {
      return Uri.decodeComponent(text).trim();
    } catch (_) {
      return text;
    }
  }

  static Map<String, String>? _normalizeHeaders(dynamic rawHeaders) {
    if (rawHeaders == null) return null;

    if (rawHeaders is String) {
      final decoded = LenientJsonDecoder.decode(rawHeaders);
      if (decoded is Map) {
        return _mapToStringMap(decoded);
      }
      return null;
    }

    if (rawHeaders is Map) {
      return _mapToStringMap(rawHeaders);
    }

    if (rawHeaders is List) {
      final headers = <String, String>{};
      for (final item in rawHeaders) {
        final text = item?.toString() ?? '';
        final index = text.indexOf(':');
        if (index <= 0) continue;
        final key = text.substring(0, index).trim();
        final value = text.substring(index + 1).trim();
        if (key.isNotEmpty && value.isNotEmpty) {
          headers[key] = value;
        }
      }
      return headers.isEmpty ? null : headers;
    }

    return null;
  }

  static Map<String, String>? _mapToStringMap(Map<dynamic, dynamic> raw) {
    final headers = <String, String>{};
    for (final entry in raw.entries) {
      final key = entry.key.toString().trim();
      final value = entry.value?.toString().trim() ?? '';
      if (key.isNotEmpty && value.isNotEmpty) {
        headers[key] = value;
      }
    }
    return headers.isEmpty ? null : headers;
  }

  /// 从 URL 文本中提取 options 里的 charset
  ///
  /// 支持格式：
  /// - `/path,{"charset":"GBK"}`
  /// - `/path,%7B%22charset%22:%22GBK%22%7D`（URL 编码）
  /// - 兼容旧格式：`/path,charset=gb2312`
  static String? extractCharset(String urlText) {
    final text = urlText.trim();
    if (text.isEmpty) return null;

    // 1) 优先解析形如: <url>,{...} 或 <url>,%7B...%7D 的 options
    String? optionsText;

    final jsonMatches = RegExp(r',\s*\{').allMatches(text).toList();
    if (jsonMatches.isNotEmpty) {
      final last = jsonMatches.last;
      final start = last.end - 1; // '{'
      optionsText = text.substring(start).trim();
    } else {
      // URL 选项可能被 URL 编码，如: ,%7B%22charset%22%3A%22GBK%22%7D
      final encodedMatches = RegExp(
        r',\s*%7B',
        caseSensitive: false,
      ).allMatches(text).toList();
      if (encodedMatches.isNotEmpty) {
        final last = encodedMatches.last;
        final start = last.end - 3; // '%' in "%7B"
        final encoded = text.substring(start).trim();
        try {
          optionsText = Uri.decodeComponent(encoded).trim();
        } catch (_) {
          // 解码失败则退回原始 encoded 文本继续尝试
          optionsText = encoded;
        }
      }
    }

    String? charset;

    if (optionsText != null && optionsText.isNotEmpty) {
      // 只做最小解析：用正则抽取 charset，避免 JSON 容错解析引入副作用
      final patterns = <RegExp>[
        RegExp(r'"charset"\s*:\s*"([^"]+)"', caseSensitive: false),
        RegExp(r"'charset'\s*:\s*'([^']+)'", caseSensitive: false),
        RegExp(r'"charset"\s*:\s*([^,}\s]+)', caseSensitive: false),
        RegExp(r'charset\s*=\s*([A-Za-z0-9_\-]+)', caseSensitive: false),
      ];

      for (final p in patterns) {
        final m = p.firstMatch(optionsText);
        final v = m?.group(1)?.trim();
        if (v != null && v.isNotEmpty) {
          charset = v;
          break;
        }
      }
    }

    // 2) 兜底：兼容旧格式在整段文本中出现 charset=GBK
    charset ??= RegExp(
      r'(?:^|[,\s])charset\s*=\s*([A-Za-z0-9_\-]+)',
      caseSensitive: false,
    ).firstMatch(text)?.group(1)?.trim();

    if (charset == null || charset.isEmpty) return null;
    return charset;
  }
}
