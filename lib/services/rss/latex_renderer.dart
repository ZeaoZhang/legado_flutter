import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

/// LaTeX 公式渲染服务
///
/// 支持从 HTML/文本中识别 LaTeX 公式并渲染为 Flutter Widget
class LatexRenderer {
  LatexRenderer._();

  /// LaTeX 分隔符模式
  /// 支持的格式：
  /// - $...$ 行内公式
  /// - $$...$$ 块级公式
  /// - \(...\) 行内公式
  /// - \[...\] 块级公式
  /// - \begin{equation}...\end{equation} 环境
  static final RegExp _latexPattern = RegExp(
    r'(\$\$[\s\S]+?\$\$)|' // $$...$$ 块级公式
    r'(\$[^\$\n]+?\$)|' // $...$ 行内公式（不跨行）
    r'(\\\[[\s\S]+?\\\])|' // \[...\] 块级公式
    r'(\\\([\s\S]+?\\\))|' // \(...\) 行内公式
    r'(\\begin\{(?:equation|align|gather|multline)\*?\}[\s\S]+?\\end\{(?:equation|align|gather|multline)\*?\})', // 环境
    multiLine: true,
  );

  /// 检查文本是否包含 LaTeX 公式
  static bool containsLatex(String? text) {
    if (text == null || text.isEmpty) return false;
    return _latexPattern.hasMatch(text);
  }

  /// 解析文本，返回混合内容列表（普通文本和 LaTeX 公式）
  static List<LatexSegment> parseContent(String text) {
    final List<LatexSegment> segments = [];
    int lastEnd = 0;

    for (final match in _latexPattern.allMatches(text)) {
      // 添加公式前的普通文本
      if (match.start > lastEnd) {
        final plainText = text.substring(lastEnd, match.start);
        if (plainText.isNotEmpty) {
          segments.add(LatexSegment.text(plainText));
        }
      }

      // 解析公式
      final latex = match.group(0)!;
      final (formula, isBlock) = _extractFormula(latex);
      segments.add(LatexSegment.latex(formula, isBlock: isBlock));

      lastEnd = match.end;
    }

    // 添加最后一段普通文本
    if (lastEnd < text.length) {
      final plainText = text.substring(lastEnd);
      if (plainText.isNotEmpty) {
        segments.add(LatexSegment.text(plainText));
      }
    }

    return segments;
  }

  /// 从匹配中提取公式内容，返回 (公式, 是否块级)
  static (String, bool) _extractFormula(String matched) {
    // $$...$$ 块级公式
    if (matched.startsWith(r'$$') && matched.endsWith(r'$$')) {
      return (matched.substring(2, matched.length - 2).trim(), true);
    }

    // $...$ 行内公式
    if (matched.startsWith(r'$') && matched.endsWith(r'$')) {
      return (matched.substring(1, matched.length - 1).trim(), false);
    }

    // \[...\] 块级公式
    if (matched.startsWith(r'\[') && matched.endsWith(r'\]')) {
      return (matched.substring(2, matched.length - 2).trim(), true);
    }

    // \(...\) 行内公式
    if (matched.startsWith(r'\(') && matched.endsWith(r'\)')) {
      return (matched.substring(2, matched.length - 2).trim(), false);
    }

    // \begin{...}...\end{...} 环境（块级）
    if (matched.startsWith(r'\begin{')) {
      return (matched, true);
    }

    return (matched, false);
  }

  /// 渲染单个 LaTeX 公式为 Widget
  static Widget renderFormula(
    String formula, {
    bool isBlock = false,
    TextStyle? textStyle,
    Color? textColor,
    Widget Function(String error)? onError,
  }) {
    final mathStyle = isBlock ? MathStyle.display : MathStyle.text;

    return Math.tex(
      formula,
      mathStyle: mathStyle,
      textStyle:
          textStyle?.copyWith(color: textColor) ??
          TextStyle(color: textColor ?? Colors.black87),
      onErrorFallback: (err) {
        if (onError != null) {
          return onError(err.message);
        }
        // 默认错误显示：显示原始公式文本
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: BoxDecoration(
            color: Colors.red.withAlpha(25),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            formula,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: (textStyle?.fontSize ?? 14) * 0.9,
              color: Colors.red.shade700,
            ),
          ),
        );
      },
    );
  }

  /// 渲染混合内容（文本 + LaTeX）为 Widget 列表
  static List<InlineSpan> renderMixedContent(
    String text, {
    TextStyle? textStyle,
    Color? textColor,
  }) {
    final segments = parseContent(text);
    final List<InlineSpan> spans = [];

    for (final segment in segments) {
      if (segment.isLatex) {
        spans.add(
          WidgetSpan(
            alignment: segment.isBlock
                ? PlaceholderAlignment.middle
                : PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 2,
                vertical: segment.isBlock ? 8 : 0,
              ),
              child: renderFormula(
                segment.content,
                isBlock: segment.isBlock,
                textStyle: textStyle,
                textColor: textColor,
              ),
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: segment.content,
            style: textStyle?.copyWith(color: textColor),
          ),
        );
      }
    }

    return spans;
  }

  /// 将包含 LaTeX 的 HTML 转换为可渲染的 Widget
  /// 适用于简单场景，复杂 HTML 应使用 flutter_html + 自定义扩展
  static Widget buildRichText(
    String text, {
    TextStyle? textStyle,
    Color? textColor,
    TextAlign textAlign = TextAlign.start,
  }) {
    if (!containsLatex(text)) {
      // 无 LaTeX，直接返回普通文本
      return Text(
        text,
        style: textStyle?.copyWith(color: textColor),
        textAlign: textAlign,
      );
    }

    final spans = renderMixedContent(
      text,
      textStyle: textStyle,
      textColor: textColor,
    );

    return Text.rich(TextSpan(children: spans), textAlign: textAlign);
  }
}

/// LaTeX 内容段落
class LatexSegment {
  final String content;
  final bool isLatex;
  final bool isBlock;

  const LatexSegment._({
    required this.content,
    required this.isLatex,
    this.isBlock = false,
  });

  factory LatexSegment.text(String content) =>
      LatexSegment._(content: content, isLatex: false);

  factory LatexSegment.latex(String content, {bool isBlock = false}) =>
      LatexSegment._(content: content, isLatex: true, isBlock: isBlock);

  @override
  String toString() =>
      'LatexSegment(${isLatex ? "latex" : "text"}, block=$isBlock, "$content")';
}
