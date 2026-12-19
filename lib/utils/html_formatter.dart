/// HTML格式化工具类
/// 对齐 Legado Android 版本的 HtmlFormatter.kt 实现
///
/// 主要功能:
/// - 将HTML转换为适合阅读器显示的纯文本格式
/// - 保留图片标签并规范化其src属性
/// - 处理HTML实体编码
/// - 智能添加段落缩进
library;

class HtmlFormatter {
  // 单例模式
  static final HtmlFormatter _instance = HtmlFormatter._internal();
  factory HtmlFormatter() => _instance;
  HtmlFormatter._internal();

  static final _documentStart = RegExp(
    r'^(?:<!--[\s\S]*?-->\s*)*(?:<!doctype\s+html\b|<(?:html|head|body)(?=[\s>]))',
    caseSensitive: false,
  );

  /// Detect document wrappers before chapter content is formatted.
  static bool isFullDocument(String html) =>
      _documentStart.hasMatch(html.trimLeft());

  // &nbsp; 实体（可能连续多个）
  static final RegExp _nbspRegex = RegExp(r'(&nbsp;)+');

  // &ensp; 和 &emsp; 实体
  static final RegExp _espRegex = RegExp(r'(&ensp;|&emsp;)');

  // 不可打印字符实体和Unicode字符
  // &thinsp; (\u2009), &zwnj; (\u200C), &zwj; (\u200D)
  static final RegExp _noPrintRegex = RegExp(
    r'(&thinsp;|&zwnj;|&zwj;|\u2009|\u200C|\u200D)',
  );

  // 换行类HTML标签: div, p, br, hr, h1-h6, article, dd, dl
  static final RegExp _wrapHtmlRegex = RegExp(
    r'</?(?:div|p|br|hr|h\d|article|dd|dl)[^>]*>',
    caseSensitive: false,
  );

  // HTML注释
  static final RegExp _commentRegex = RegExp(r'<!--[^>]*-->');

  // 非img的HTML标签（用于formatKeepImg）
  static final RegExp _notImgHtmlRegex = RegExp(
    r'</?(?!img)[a-zA-Z]+(?=[ >])[^<>]*>',
    caseSensitive: false,
  );

  // 所有HTML标签
  static final RegExp _otherHtmlRegex = RegExp(
    r'</?[a-zA-Z]+(?=[ >])[^<>]*>',
    caseSensitive: false,
  );

  // 图片标签匹配正则
  // 支持三种情况:
  // 1. src属性包含{...}模板的img标签
  // 2. data-src或src属性的img标签
  // 3. 其他data-*属性的img标签
  static final RegExp _formatImagePattern = RegExp(
    r'''<img[^>]*\ssrc\s*=\s*['"]([^'"{>]*\{(?:[^{}]|\{[^}>]+\})+\})['"][^>]*>|<img[^>]*\s(?:data-src|src)\s*=\s*['"]([^'">]+)['"][^>]*>|<img[^>]*\sdata-[^=>]*=\s*['"]([^'">]*)['"][^>]*>''',
    caseSensitive: false,
  );

  // 缩进处理正则
  static final RegExp _indent1Regex = RegExp(r'\s*\n+\s*');
  static final RegExp _indent2Regex = RegExp(r'^[\n\s]+');
  static final RegExp _lastRegex = RegExp(r'[\n\s]+$');

  /// 格式化HTML内容（移除所有HTML标签）
  ///
  /// [html] 原始HTML内容
  /// [otherRegex] 用于匹配要移除的HTML标签的正则，默认匹配所有标签
  String format(String? html, {RegExp? otherRegex}) {
    if (html == null || html.isEmpty) return '';

    otherRegex ??= _otherHtmlRegex;

    return html
        .replaceAll(_nbspRegex, ' ') // &nbsp; -> 空格
        .replaceAll(_espRegex, ' ') // &ensp;/&emsp; -> 空格
        .replaceAll(_noPrintRegex, '') // 移除不可打印字符
        .replaceAll(_wrapHtmlRegex, '\n') // 换行标签 -> 换行符
        .replaceAll(_commentRegex, '') // 移除注释
        .replaceAll(otherRegex, '') // 移除其他HTML标签
        .replaceAll(_indent1Regex, '\n　　') // 换行+空白 -> 换行+缩进
        .replaceAll(_indent2Regex, '　　') // 开头空白 -> 缩进
        .replaceAll(_lastRegex, ''); // 移除末尾空白
  }

  /// 格式化HTML内容并保留图片标签
  ///
  /// [html] 原始HTML内容
  /// [baseUrl] 基础URL，用于将相对图片路径转换为绝对路径
  String formatKeepImg(String? html, {String? baseUrl}) {
    if (html == null || html.isEmpty) return '';

    // 第一步：使用format方法处理，但保留img标签
    String keepImgHtml = format(html, otherRegex: _notImgHtmlRegex);

    // 第二步：规范化所有img标签
    final matcher = _formatImagePattern.allMatches(keepImgHtml);
    if (matcher.isEmpty) {
      return keepImgHtml;
    }

    final sb = StringBuffer();
    int appendPos = 0;

    for (final match in matcher) {
      // 添加匹配之前的内容
      sb.write(keepImgHtml.substring(appendPos, match.start));

      // 提取图片URL（按优先级：group1 > group2 > group3）
      String? imgSrc = match.group(1) ?? match.group(2) ?? match.group(3);

      if (imgSrc != null && imgSrc.isNotEmpty) {
        // 转换为绝对URL
        final absoluteUrl = _getAbsoluteUrl(baseUrl, imgSrc);
        sb.write('<img src="$absoluteUrl">');
      }

      appendPos = match.end;
    }

    // 添加最后剩余的内容
    if (appendPos < keepImgHtml.length) {
      sb.write(keepImgHtml.substring(appendPos));
    }

    return sb.toString();
  }

  /// 将相对URL转换为绝对URL
  String _getAbsoluteUrl(String? baseUrl, String url) {
    if (url.isEmpty) return url;

    // 已经是绝对URL
    if (url.startsWith('http://') ||
        url.startsWith('https://') ||
        url.startsWith('data:')) {
      return url;
    }

    // 没有baseUrl，无法转换
    if (baseUrl == null || baseUrl.isEmpty) {
      return url;
    }

    try {
      final base = Uri.parse(baseUrl);
      final resolved = base.resolve(url);
      return resolved.toString();
    } catch (e) {
      return url;
    }
  }

  /// 简单格式化（仅处理基本HTML实体和标签）
  /// 用于快速清理不需要完整格式化的内容
  String simpleFormat(String? html) {
    if (html == null || html.isEmpty) return '';

    return html
        .replaceAll(_nbspRegex, ' ')
        .replaceAll(_espRegex, ' ')
        .replaceAll(_noPrintRegex, '')
        .replaceAll(_wrapHtmlRegex, '\n')
        .replaceAll(_commentRegex, '')
        .replaceAll(_otherHtmlRegex, '')
        .trim();
  }

  /// 解码常见HTML实体
  /// 注意：&amp; 必须最后处理，避免二次解码
  static String unescapeHtml(String text) {
    if (!text.contains('&')) return text;

    return text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ensp;', ' ')
        .replaceAll('&emsp;', ' ')
        .replaceAll('&thinsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&laquo;', '«')
        .replaceAll('&raquo;', '»')
        .replaceAll('&ldquo;', '"')
        .replaceAll('&rdquo;', '"')
        .replaceAll('&lsquo;', '\u2018')
        .replaceAll('&rsquo;', '\u2019')
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&hellip;', '…')
        .replaceAll('&copy;', '©')
        .replaceAll('&reg;', '®')
        .replaceAll('&trade;', '™')
        .replaceAll('&amp;', '&'); // 必须最后处理
  }

  /// 解码数字HTML实体（如 &#60; &#x3C;）
  static String unescapeNumericEntities(String text) {
    if (!text.contains('&#')) return text;

    // 处理十进制实体 &#60;
    text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
      final code = int.tryParse(match.group(1) ?? '');
      if (code != null && code > 0 && code < 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return match.group(0) ?? '';
    });

    // 处理十六进制实体 &#x3C;
    text = text.replaceAllMapped(RegExp(r'&#[xX]([0-9a-fA-F]+);'), (match) {
      final code = int.tryParse(match.group(1) ?? '', radix: 16);
      if (code != null && code > 0 && code < 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return match.group(0) ?? '';
    });

    return text;
  }

  /// 完整的HTML实体解码
  static String fullUnescape(String text) {
    if (!text.contains('&')) return text;
    return unescapeHtml(unescapeNumericEntities(text));
  }
}
