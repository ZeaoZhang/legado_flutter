import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_char.dart';

/// 文本选择结果
class TextSelectionResult {
  /// 起始字符索引
  final int startOffset;

  /// 结束字符索引
  final int endOffset;

  /// 选中的文本内容
  final String selectedText;

  /// 选择区域的矩形范围（用于显示菜单）
  final Rect selectionRect;

  const TextSelectionResult({
    required this.startOffset,
    required this.endOffset,
    required this.selectedText,
    required this.selectionRect,
  });

  /// 获取选择长度
  int get length => endOffset - startOffset;

  /// 检查是否为空选择
  bool get isEmpty => selectedText.isEmpty || startOffset == endOffset;

  @override
  String toString() {
    return 'TextSelectionResult(start: $startOffset, end: $endOffset, text: "${selectedText.substring(0, selectedText.length > 20 ? 20 : selectedText.length)}...")';
  }
}

/// 文本选择服务
/// 处理阅读页面的文本选择逻辑
class TextSelectionService {
  /// 从文本字符列表中根据位置查找字符索引
  ///
  /// [chars] 文本字符列表
  /// [localPosition] 点击/长按的局部坐标
  /// Returns: 字符在文本中的索引，如果未找到返回-1
  static int findCharIndexByPosition(
    List<TextChar> chars,
    Offset localPosition,
  ) {
    for (final char in chars) {
      final rect = Rect.fromLTWH(char.x, char.y, char.width, char.height);
      if (rect.contains(localPosition)) {
        return char.index;
      }
    }
    return -1;
  }

  /// 从文本字符列表中根据两个位置创建选择范围
  ///
  /// [chars] 文本字符列表
  /// [startPosition] 起始位置
  /// [endPosition] 结束位置
  /// [content] 完整的文本内容
  /// Returns: 文本选择结果，如果无效则返回null
  static TextSelectionResult? createSelection(
    List<TextChar> chars,
    Offset startPosition,
    Offset endPosition,
    String content,
  ) {
    final startIndex = findCharIndexByPosition(chars, startPosition);
    final endIndex = findCharIndexByPosition(chars, endPosition);

    if (startIndex == -1 || endIndex == -1) {
      return null;
    }

    // 确保start <= end
    final start = startIndex < endIndex ? startIndex : endIndex;
    final end = startIndex < endIndex ? endIndex : startIndex;

    // 获取选中的文本
    if (start >= content.length || end > content.length) {
      return null;
    }

    final selectedText = content.substring(start, end);
    if (selectedText.isEmpty) {
      return null;
    }

    // 计算选择区域的矩形范围
    final selectionRect = _calculateSelectionRect(chars, start, end);

    return TextSelectionResult(
      startOffset: start,
      endOffset: end,
      selectedText: selectedText,
      selectionRect: selectionRect,
    );
  }

  /// 从单个点击位置扩展选择（按词）
  ///
  /// [content] 完整的文本内容
  /// [index] 点击位置的字符索引
  /// [chars] 文本字符列表
  /// Returns: 文本选择结果
  static TextSelectionResult? expandSelectionByWord(
    String content,
    int index,
    List<TextChar> chars,
  ) {
    if (index < 0 || index >= content.length) {
      return null;
    }

    // 找到词的边界
    int start = index;
    int end = index + 1;

    // 向前查找词的开始（遇到空格、标点或特殊字符停止）
    while (start > 0 && _isWordChar(content[start - 1])) {
      start--;
    }

    // 向后查找词的结束
    while (end < content.length && _isWordChar(content[end])) {
      end++;
    }

    final selectedText = content.substring(start, end);
    if (selectedText.isEmpty) {
      return null;
    }

    final selectionRect = _calculateSelectionRect(chars, start, end);

    return TextSelectionResult(
      startOffset: start,
      endOffset: end,
      selectedText: selectedText,
      selectionRect: selectionRect,
    );
  }

  /// 按句子扩展选择
  ///
  /// [content] 完整的文本内容
  /// [index] 点击位置的字符索引
  /// [chars] 文本字符列表
  /// Returns: 文本选择结果
  static TextSelectionResult? expandSelectionBySentence(
    String content,
    int index,
    List<TextChar> chars,
  ) {
    if (index < 0 || index >= content.length) {
      return null;
    }

    // 句子结束标记
    const sentenceEnders = ['.', '!', '?', '。', '！', '?', '…', '\n'];

    int start = index;
    int end = index + 1;

    // 向前查找句子开始
    while (start > 0) {
      final char = content[start - 1];
      if (sentenceEnders.contains(char)) {
        break;
      }
      start--;
    }

    // 向后查找句子结束
    while (end < content.length) {
      final char = content[end - 1];
      if (sentenceEnders.contains(char)) {
        break;
      }
      end++;
    }

    // 移除前后空白
    while (start < end && _isWhitespace(content[start])) {
      start++;
    }
    while (end > start && _isWhitespace(content[end - 1])) {
      end--;
    }

    if (start >= end) {
      return null;
    }

    final selectedText = content.substring(start, end);
    final selectionRect = _calculateSelectionRect(chars, start, end);

    return TextSelectionResult(
      startOffset: start,
      endOffset: end,
      selectedText: selectedText,
      selectionRect: selectionRect,
    );
  }

  /// 按段落扩展选择
  ///
  /// [content] 完整的文本内容
  /// [index] 点击位置的字符索引
  /// [chars] 文本字符列表
  /// Returns: 文本选择结果
  static TextSelectionResult? expandSelectionByParagraph(
    String content,
    int index,
    List<TextChar> chars,
  ) {
    if (index < 0 || index >= content.length) {
      return null;
    }

    int start = index;
    int end = index + 1;

    // 向前查找段落开始（双换行或文档开始）
    while (start > 0) {
      if (content[start - 1] == '\n') {
        // 检查是否是双换行
        if (start > 1 && content[start - 2] == '\n') {
          break;
        }
      }
      start--;
    }

    // 向后查找段落结束（双换行或文档结束）
    while (end < content.length) {
      if (content[end] == '\n') {
        // 检查是否是双换行
        if (end + 1 < content.length && content[end + 1] == '\n') {
          break;
        }
      }
      end++;
    }

    // 移除前后空白
    while (start < end && _isWhitespace(content[start])) {
      start++;
    }
    while (end > start && _isWhitespace(content[end - 1])) {
      end--;
    }

    if (start >= end) {
      return null;
    }

    final selectedText = content.substring(start, end);
    final selectionRect = _calculateSelectionRect(chars, start, end);

    return TextSelectionResult(
      startOffset: start,
      endOffset: end,
      selectedText: selectedText,
      selectionRect: selectionRect,
    );
  }

  /// 调整选择范围（拖拽句柄时）
  ///
  /// [currentSelection] 当前选择
  /// [newPosition] 新位置
  /// [chars] 文本字符列表
  /// [content] 完整的文本内容
  /// [isStartHandle] 是否是起始句柄（否则是结束句柄）
  /// Returns: 新的选择结果
  static TextSelectionResult? adjustSelection(
    TextSelectionResult currentSelection,
    Offset newPosition,
    List<TextChar> chars,
    String content,
    bool isStartHandle,
  ) {
    final newIndex = findCharIndexByPosition(chars, newPosition);
    if (newIndex == -1) {
      return currentSelection;
    }

    int start = currentSelection.startOffset;
    int end = currentSelection.endOffset;

    if (isStartHandle) {
      start = newIndex;
      // 确保start不超过end
      if (start > end) {
        final temp = start;
        start = end;
        end = temp;
      }
    } else {
      end = newIndex;
      // 确保end不小于start
      if (end < start) {
        final temp = start;
        start = end;
        end = temp;
      }
    }

    if (start >= content.length || end > content.length || start >= end) {
      return currentSelection;
    }

    final selectedText = content.substring(start, end);
    final selectionRect = _calculateSelectionRect(chars, start, end);

    return TextSelectionResult(
      startOffset: start,
      endOffset: end,
      selectedText: selectedText,
      selectionRect: selectionRect,
    );
  }

  /// 计算选择区域的矩形范围
  static Rect _calculateSelectionRect(
    List<TextChar> chars,
    int startOffset,
    int endOffset,
  ) {
    if (chars.isEmpty || startOffset >= endOffset) {
      return Rect.zero;
    }

    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;

    for (final char in chars) {
      if (char.index >= startOffset && char.index < endOffset) {
        minX = minX < char.x ? minX : char.x;
        minY = minY < char.y ? minY : char.y;
        maxX = maxX > char.x + char.width ? maxX : char.x + char.width;
        maxY = maxY > char.y + char.height ? maxY : char.y + char.height;
      }
    }

    if (minX == double.infinity) {
      return Rect.zero;
    }

    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  /// 检查字符是否是单词字符（字母、数字、中文等）
  static bool _isWordChar(String char) {
    if (char.isEmpty) return false;

    final code = char.codeUnitAt(0);

    // 中文字符范围
    if (code >= 0x4E00 && code <= 0x9FA5) return true;

    // 英文字母和数字
    if ((code >= 0x41 && code <= 0x5A) || // A-Z
        (code >= 0x61 && code <= 0x7A) || // a-z
        (code >= 0x30 && code <= 0x39)) {
      // 0-9
      return true;
    }

    // 其他语言字符（简单判断）
    if (code > 0x7F) return true;

    return false;
  }

  /// 检查字符是否是空白字符
  static bool _isWhitespace(String char) {
    return char == ' ' || char == '\t' || char == '\n' || char == '\r';
  }

  /// 从文本内容中根据offset获取上下文文本
  ///
  /// [content] 完整文本
  /// [startOffset] 起始位置
  /// [endOffset] 结束位置
  /// [contextLength] 上下文长度（前后各取的字符数）
  /// Returns: 包含上下文的文本
  static String getTextWithContext(
    String content,
    int startOffset,
    int endOffset, {
    int contextLength = 50,
  }) {
    final contextStart = (startOffset - contextLength).clamp(0, content.length);
    final contextEnd = (endOffset + contextLength).clamp(0, content.length);

    final prefix = contextStart > 0 ? '...' : '';
    final suffix = contextEnd < content.length ? '...' : '';

    return prefix + content.substring(contextStart, contextEnd) + suffix;
  }
}
