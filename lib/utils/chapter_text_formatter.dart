/// 章节文本格式化工具
///
/// 用于阅读器章节正文的清洗与段首缩进处理。
///
/// 注意：Dart 的 `String.trim/trimLeft` 会把全角空格（\u3000）当作空白删除。
/// 章节正文通常用全角空格做段首缩进，如果对整章正文使用 `trim()`，会导致
/// “每章第一段”缩进被吃掉（因为它位于字符串开头）。
library;

class ChapterTextFormatter {
  /// 默认段首缩进：两个全角空格（\u3000）
  static const String defaultIndent = '　　';

  // 仅移除“普通”空白：空格/制表符/回车/换行（不包含全角空格 \u3000）
  static final RegExp _leadingAsciiWhitespace = RegExp(r'^[ \t\r\n]+');
  static final RegExp _leadingBom = RegExp(r'^\uFEFF');

  /// 规范化章节正文：
  /// - 移除 BOM
  /// - 移除开头的换行/普通空白（不移除全角空格）
  /// - 移除末尾空白
  /// - 确保首段段首缩进
  static String normalize(String text, {String indent = defaultIndent}) {
    var result = text.replaceFirst(_leadingBom, '');
    result = result.replaceFirst(_leadingAsciiWhitespace, '');
    result = result.trimRight();
    return ensureFirstParagraphIndent(result, indent: indent);
  }

  /// 确保章节首段有段首缩进（默认两个全角空格）。
  ///
  /// - 如果已以全角空格开头，则不重复添加
  /// - 如果以换行/普通空白开头，则替换为缩进
  /// - 否则直接在开头追加缩进
  static String ensureFirstParagraphIndent(
    String text, {
    String indent = defaultIndent,
  }) {
    if (text.isEmpty) return text;

    // 已有缩进（兼容只缩进一个全角空格的文本）
    if (text.startsWith(indent) || text.startsWith('　')) {
      return text;
    }

    final replaced = text.replaceFirst(_leadingAsciiWhitespace, indent);
    if (replaced != text) {
      return replaced;
    }

    return '$indent$text';
  }
}
