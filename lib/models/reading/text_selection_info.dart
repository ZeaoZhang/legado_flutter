import 'package:flutter/material.dart';

/// 文本选择信息
///
/// 封装了文本选择的所有必要信息，包括位置、文本内容和高亮区域
class TextSelectionInfo {
  /// 起始字符的全局索引（在整个章节中）
  final int startIndex;

  /// 结束字符的全局索引（在整个章节中）
  final int endIndex;

  /// 选中的文本内容
  final String selectedText;

  /// 选中区域的矩形列表（用于绘制高亮背景）
  final List<Rect> highlightRects;

  /// 起始光标位置（屏幕坐标）
  final Offset startCursorPosition;

  /// 结束光标位置（屏幕坐标）
  final Offset endCursorPosition;

  const TextSelectionInfo({
    required this.startIndex,
    required this.endIndex,
    required this.selectedText,
    required this.highlightRects,
    required this.startCursorPosition,
    required this.endCursorPosition,
  });

  /// 选择是否为空
  bool get isEmpty => startIndex == endIndex;

  /// 选择的字符数量
  int get length => (endIndex - startIndex + 1).abs();

  /// 复制选择信息，支持部分字段更新
  TextSelectionInfo copyWith({
    int? startIndex,
    int? endIndex,
    String? selectedText,
    List<Rect>? highlightRects,
    Offset? startCursorPosition,
    Offset? endCursorPosition,
  }) {
    return TextSelectionInfo(
      startIndex: startIndex ?? this.startIndex,
      endIndex: endIndex ?? this.endIndex,
      selectedText: selectedText ?? this.selectedText,
      highlightRects: highlightRects ?? this.highlightRects,
      startCursorPosition: startCursorPosition ?? this.startCursorPosition,
      endCursorPosition: endCursorPosition ?? this.endCursorPosition,
    );
  }

  @override
  String toString() {
    final String preview = selectedText.length > 20
        ? '${selectedText.substring(0, 20)}...'
        : selectedText;
    return 'TextSelectionInfo(start: $startIndex, end: $endIndex, '
        'text: "$preview", rects: ${highlightRects.length})';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is TextSelectionInfo &&
        other.startIndex == startIndex &&
        other.endIndex == endIndex &&
        other.selectedText == selectedText;
  }

  @override
  int get hashCode => Object.hash(startIndex, endIndex, selectedText);
}
