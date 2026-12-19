import 'package:flutter/material.dart'; // Import for TextSpan and TextBox

/// 文本行
class TextLine {
  final TextSpan textSpan; // Store the TextSpan for the line
  final List<TextBox> textLayout; // Store layout info for highlighting
  final double lineTop;
  final double lineBottom;
  final int lineStart;
  final int lineEnd;
  final bool isTitle;
  final bool isParagraphStart;
  final bool isParagraphEnd;
  final double height;

  const TextLine({
    required this.textSpan,
    required this.textLayout,
    required this.lineTop,
    required this.lineBottom,
    required this.lineStart,
    required this.lineEnd,
    this.isTitle = false,
    this.isParagraphStart = false,
    this.isParagraphEnd = false,
    required this.height,
  });

  String get text => textSpan.text ?? '';

  double get width {
    if (textLayout.isEmpty) return 0;
    // The width of the line is the right edge of the last character's bounding box
    return textLayout.last.right;
  }

  bool get isEmptyLine => text.trim().isEmpty;

  /// 获取指定X坐标处的字符索引
  int getCharIndexAtX(double x) {
    if (textLayout.isEmpty) return -1;

    for (int i = 0; i < textLayout.length; i++) {
      final box = textLayout[i];
      if (x >= box.left && x < box.right) {
        return lineStart + i; // Return global character index
      }
    }

    // If not found, return the index of the closest character
    // This logic might need refinement based on actual TextPainter behavior
    if (x < textLayout.first.left) return lineStart;
    if (x > textLayout.last.right) return lineEnd;

    return -1;
  }

  @override
  String toString() {
    return 'TextLine(text: $text, layout: ${textLayout.length}, height: $height, isTitle: $isTitle, paragraphStart: $isParagraphStart, paragraphEnd: $isParagraphEnd)';
  }
}
