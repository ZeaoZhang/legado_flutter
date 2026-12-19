import 'package:flutter/material.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/reading/text_selection_info.dart';
import 'package:legado_ios/models/read_config.dart';

/// 文本选择服务
///
/// 负责处理文本选择相关的核心逻辑，包括坐标转换、范围计算和高亮矩形计算
class TextSelectionService {
  /// 将屏幕坐标转换为文本页面中的字符索引
  ///
  /// [offset] 相对于页面内容区域的局部坐标
  /// [page] 当前文本页面
  /// [config] 阅读配置（用于获取边距信息）
  ///
  /// 返回全局字符索引，如果坐标无效则返回 null
  int? getCharIndexAtPosition(Offset offset, TextPage page, ReadConfig config) {
    // 调整坐标：减去页面边距，得到内容区域的局部坐标
    final Offset adjustedOffset = Offset(
      offset.dx - config.pageMargin.left,
      offset.dy - config.pageMargin.top,
    );

    // 使用 TextPage 的方法获取字符索引
    return page.getCharIndexAtPosition(adjustedOffset);
  }

  /// 获取文本选择信息
  ///
  /// [startOffset] 选择起始位置的屏幕坐标
  /// [endOffset] 选择结束位置的屏幕坐标
  /// [page] 当前文本页面
  /// [config] 阅读配置
  ///
  /// 返回包含选择文本、高亮矩形和光标位置的 TextSelectionInfo，
  /// 如果选择无效则返回 null
  TextSelectionInfo? getSelection(
    Offset startOffset,
    Offset endOffset,
    TextPage page,
    ReadConfig config,
  ) {
    // 1. 转换坐标为字符索引
    final int? startIndex = getCharIndexAtPosition(startOffset, page, config);
    final int? endIndex = getCharIndexAtPosition(endOffset, page, config);

    if (startIndex == null || endIndex == null) {
      return null;
    }

    // 2. 确保 start <= end（处理反向选择）
    final int actualStart = startIndex < endIndex ? startIndex : endIndex;
    final int actualEnd = startIndex < endIndex ? endIndex : startIndex;

    // 3. 提取选中的文本
    final String selectedText = _extractTextInRange(
      actualStart,
      actualEnd,
      page,
    );

    if (selectedText.isEmpty) {
      return null;
    }

    // 4. 计算高亮矩形列表
    final List<Rect> highlightRects = calculateSelectionRects(
      actualStart,
      actualEnd,
      page,
      config,
    );

    // 5. 计算光标位置（基于高亮矩形）
    final Offset startCursorPos = _calculateCursorPosition(
      actualStart,
      page,
      config,
      isStart: true,
    );

    final Offset endCursorPos = _calculateCursorPosition(
      actualEnd,
      page,
      config,
      isStart: false,
    );

    return TextSelectionInfo(
      startIndex: actualStart,
      endIndex: actualEnd,
      selectedText: selectedText,
      highlightRects: highlightRects,
      startCursorPosition: startCursorPos,
      endCursorPosition: endCursorPos,
    );
  }

  /// 计算选中区域的高亮矩形列表
  ///
  /// [startIndex] 起始字符的全局索引
  /// [endIndex] 结束字符的全局索引
  /// [page] 当前文本页面
  /// [config] 阅读配置
  ///
  /// 返回需要绘制高亮的矩形列表（可能跨多行）
  List<Rect> calculateSelectionRects(
    int startIndex,
    int endIndex,
    TextPage page,
    ReadConfig config,
  ) {
    final List<Rect> rects = <Rect>[];

    // 找到包含 startIndex 和 endIndex 的行
    int? startLineIndex;
    int? endLineIndex;

    for (int i = 0; i < page.lines.length; i++) {
      final TextLine line = page.lines[i];
      if (line.isTitle) continue; // 跳过标题行

      if (startIndex >= line.lineStart && startIndex <= line.lineEnd) {
        startLineIndex = i;
      }
      if (endIndex >= line.lineStart && endIndex <= line.lineEnd) {
        endLineIndex = i;
        break; // 找到结束行后可以停止
      }
    }

    if (startLineIndex == null || endLineIndex == null) {
      return rects;
    }

    // 如果在同一行
    if (startLineIndex == endLineIndex) {
      final Rect? rect = _calculateSingleLineRect(
        startIndex,
        endIndex,
        page.lines[startLineIndex],
        config,
      );
      if (rect != null) {
        rects.add(rect);
      }
    } else {
      // 跨多行选择
      // 1. 第一行：从 startIndex 到行尾
      final Rect? firstLineRect = _calculateSingleLineRect(
        startIndex,
        page.lines[startLineIndex].lineEnd,
        page.lines[startLineIndex],
        config,
      );
      if (firstLineRect != null) {
        rects.add(firstLineRect);
      }

      // 2. 中间行：整行选中
      for (int i = startLineIndex + 1; i < endLineIndex; i++) {
        final TextLine line = page.lines[i];
        if (line.isTitle) continue;

        final Rect? lineRect = _calculateSingleLineRect(
          line.lineStart,
          line.lineEnd,
          line,
          config,
        );
        if (lineRect != null) {
          rects.add(lineRect);
        }
      }

      // 3. 最后一行：从行首到 endIndex
      final Rect? lastLineRect = _calculateSingleLineRect(
        page.lines[endLineIndex].lineStart,
        endIndex,
        page.lines[endLineIndex],
        config,
      );
      if (lastLineRect != null) {
        rects.add(lastLineRect);
      }
    }

    return rects;
  }

  /// 检查选择是否有效
  ///
  /// [startOffset] 选择起始位置
  /// [endOffset] 选择结束位置
  /// [page] 当前文本页面
  /// [config] 阅读配置
  ///
  /// 返回选择是否在有效区域内
  bool isValidSelection(
    Offset startOffset,
    Offset endOffset,
    TextPage page,
    ReadConfig config,
  ) {
    // 检查坐标是否在有效范围内
    final Rect validArea = Rect.fromLTWH(
      config.pageMargin.left,
      config.pageMargin.top,
      page.width - config.pageMargin.horizontal,
      page.height - config.pageMargin.vertical,
    );

    if (!validArea.contains(startOffset) || !validArea.contains(endOffset)) {
      return false;
    }

    // 检查是否能找到字符索引
    final int? startIndex = getCharIndexAtPosition(startOffset, page, config);
    final int? endIndex = getCharIndexAtPosition(endOffset, page, config);

    return startIndex != null && endIndex != null && startIndex != endIndex;
  }

  /// 提取指定范围的文本
  String _extractTextInRange(int startIndex, int endIndex, TextPage page) {
    final StringBuffer buffer = StringBuffer();

    for (final TextLine line in page.lines) {
      if (line.isTitle) continue;

      // 跳过不在选择范围内的行
      if (line.lineEnd < startIndex || line.lineStart > endIndex) {
        continue;
      }

      // 计算在当前行中的选择范围
      final int lineStartInRange = line.lineStart < startIndex
          ? startIndex
          : line.lineStart;
      final int lineEndInRange = line.lineEnd > endIndex
          ? endIndex
          : line.lineEnd;

      // 提取文本
      final int startOffset = lineStartInRange - line.lineStart;
      final int endOffset = lineEndInRange - line.lineStart + 1;

      if (startOffset >= 0 && endOffset <= line.text.length) {
        buffer.write(line.text.substring(startOffset, endOffset));

        // 如果不是最后一行，添加换行符
        if (line.lineEnd < endIndex) {
          buffer.write('\n');
        }
      }
    }

    return buffer.toString();
  }

  /// 计算单行中的选择矩形
  Rect? _calculateSingleLineRect(
    int startIndex,
    int endIndex,
    TextLine line,
    ReadConfig config,
  ) {
    if (line.textLayout.isEmpty) {
      return null;
    }

    // 计算在行内的偏移
    final int startOffset = startIndex - line.lineStart;
    final int endOffset = endIndex - line.lineStart;

    // 边界检查
    if (startOffset < 0 ||
        endOffset >= line.textLayout.length ||
        startOffset > endOffset) {
      return null;
    }

    // 获取起始和结束字符的边界框
    final TextBox startBox = line.textLayout[startOffset];
    final TextBox endBox = line.textLayout[endOffset];

    // 构建矩形（加上页面边距）
    return Rect.fromLTRB(
      startBox.left + config.pageMargin.left,
      line.lineTop + config.pageMargin.top,
      endBox.right + config.pageMargin.left,
      line.lineBottom + config.pageMargin.top,
    );
  }

  /// 计算光标位置
  Offset _calculateCursorPosition(
    int charIndex,
    TextPage page,
    ReadConfig config, {
    required bool isStart,
  }) {
    // 找到包含该字符的行
    for (final TextLine line in page.lines) {
      if (line.isTitle) continue;

      if (charIndex >= line.lineStart && charIndex <= line.lineEnd) {
        final int offset = charIndex - line.lineStart;

        if (offset >= 0 && offset < line.textLayout.length) {
          final TextBox box = line.textLayout[offset];

          // 对于起始光标，使用左边缘；对于结束光标，使用右边缘
          final double x = isStart ? box.left : box.right;

          return Offset(
            x + config.pageMargin.left,
            (isStart ? line.lineBottom : line.lineTop) + config.pageMargin.top,
          );
        }
      }
    }

    // 如果找不到，返回默认位置
    return Offset(config.pageMargin.left, config.pageMargin.top);
  }
}
