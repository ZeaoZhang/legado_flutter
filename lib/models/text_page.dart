import 'package:legado_ios/models/text_line.dart';
import 'package:flutter/material.dart'; // For TextSelection

/// 字符信息
class CharInfo {
  final int index;
  final double x;
  final double y;

  const CharInfo({required this.index, required this.x, required this.y});
}

/// 文本页面
class TextPage {
  final List<TextLine> lines;
  final String title;
  final int pageIndex;
  final int totalPages;
  final int chapterIndex;
  final String chapterTitle;
  final double width;
  final double height;
  final int textStart;
  final int textEnd;

  const TextPage({
    required this.lines,
    required this.title,
    required this.pageIndex,
    required this.totalPages,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.width,
    required this.height,
    required this.textStart,
    required this.textEnd,
  });

  /// 创建一个空的 TextPage（用于对象池）
  factory TextPage.empty() {
    return const TextPage(
      lines: <TextLine>[],
      title: '',
      pageIndex: 0,
      totalPages: 0,
      chapterIndex: 0,
      chapterTitle: '',
      width: 0,
      height: 0,
      textStart: 0,
      textEnd: 0,
    );
  }

  String get text => lines.map((line) => line.text).join('\n');

  int get totalChars => textEnd - textStart + 1;

  /// 获取指定X,Y坐标处的字符的全局索引
  int? getCharIndexAtPosition(Offset localPosition) {
    for (final line in lines) {
      if (localPosition.dy >= line.lineTop &&
          localPosition.dy < line.lineBottom) {
        final charIndexInLine = line.getCharIndexAtX(localPosition.dx);
        if (charIndexInLine != -1) {
          return charIndexInLine; // This is already a global index from TextLine
        }
      }
    }
    return null;
  }

  /// Selects a range of characters within the page.
  /// This method is now a no-op as selection rendering is handled by TextPagePainter.
  TextPage selectRange(int startChar, int endChar) {
    // Selection is now handled by TextPagePainter based on global indices.
    // This method can be removed or made a no-op.
    return this;
  }

  /// Clears any selection within the page.
  /// This method is now a no-op as selection rendering is handled by TextPagePainter.
  TextPage clearSelection() {
    // Selection is now handled by TextPagePainter based on global indices.
    // This method can be removed or made a no-op.
    return this;
  }

  double get progress => totalPages <= 0 ? 0.0 : (pageIndex + 1) / totalPages;

  /// 获取指定坐标处的字符信息
  CharInfo? getCharAt(double x, double y) {
    for (final line in lines) {
      if (y >= line.lineTop && y < line.lineBottom) {
        final charIndexInLine = line.getCharIndexAtX(x);
        if (charIndexInLine != -1) {
          return CharInfo(index: charIndexInLine, x: x, y: y);
        }
      }
    }
    return null;
  }

  /// 根据索引获取字符信息
  CharInfo? getCharByIndex(int index) {
    // 简化实现：返回第一行的位置
    // 实际实现应该计算准确的字符位置
    if (lines.isNotEmpty) {
      return CharInfo(index: index, x: 0, y: lines.first.lineTop);
    }
    return null;
  }

  @override
  String toString() {
    return 'TextPage(title: $title, page: ${pageIndex + 1}/$totalPages, lines: ${lines.length}, chars: $totalChars)';
  }
}
