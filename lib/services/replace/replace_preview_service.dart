import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/replace_rule.dart';

/// 替换差异信息
class ReplaceDiff {
  /// 原始文本
  final String original;

  /// 替换后的文本
  final String replaced;

  /// 差异位置列表
  final List<DiffPosition> positions;

  const ReplaceDiff({
    required this.original,
    required this.replaced,
    required this.positions,
  });

  /// 是否有变化
  bool get hasChanges => positions.isNotEmpty;

  /// 变化数量
  int get changeCount => positions.length;
}

/// 差异位置
class DiffPosition {
  /// 原始文本中的起始位置
  final int originalStart;

  /// 原始文本中的结束位置
  final int originalEnd;

  /// 替换后文本中的起始位置
  final int replacedStart;

  /// 替换后文本中的结束位置
  final int replacedEnd;

  /// 原始文本片段
  final String originalText;

  /// 替换后的文本片段
  final String replacedText;

  const DiffPosition({
    required this.originalStart,
    required this.originalEnd,
    required this.replacedStart,
    required this.replacedEnd,
    required this.originalText,
    required this.replacedText,
  });

  /// 原始文本长度
  int get originalLength => originalEnd - originalStart;

  /// 替换后文本长度
  int get replacedLength => replacedEnd - replacedStart;

  /// 长度变化
  int get lengthDiff => replacedLength - originalLength;
}

/// 替换预览结果
class ReplacePreviewResult {
  /// 应用的规则
  final ReplaceRule rule;

  /// 差异信息
  final ReplaceDiff diff;

  /// 匹配次数
  final int matchCount;

  const ReplacePreviewResult({
    required this.rule,
    required this.diff,
    required this.matchCount,
  });

  /// 是否有变化
  bool get hasChanges => diff.hasChanges;
}

/// 替换预览服务
///
/// 提供替换效果的预览功能，包括：
/// - 对比替换前后内容
/// - 高亮显示变更位置
/// - 统计替换次数
class ReplacePreviewService {
  static ReplacePreviewService? _instance;

  static ReplacePreviewService get instance {
    _instance ??= ReplacePreviewService._();
    return _instance!;
  }

  ReplacePreviewService._();

  /// 预览单个规则的替换效果
  ///
  /// [content] 要预览的内容
  /// [rule] 要应用的规则
  /// [isTitle] 是否为标题
  ReplacePreviewResult previewRule(
    String content,
    ReplaceRule rule, {
    bool isTitle = false,
  }) {
    // 检查规则是否适用
    if (!rule.isValid() || content.isEmpty) {
      return ReplacePreviewResult(
        rule: rule,
        diff: ReplaceDiff(original: content, replaced: content, positions: []),
        matchCount: 0,
      );
    }

    // 检查作用域
    if (isTitle && !rule.scopeTitle) {
      return ReplacePreviewResult(
        rule: rule,
        diff: ReplaceDiff(original: content, replaced: content, positions: []),
        matchCount: 0,
      );
    }

    if (!isTitle && !rule.scopeContent) {
      return ReplacePreviewResult(
        rule: rule,
        diff: ReplaceDiff(original: content, replaced: content, positions: []),
        matchCount: 0,
      );
    }

    try {
      // 执行替换
      final replacedContent = rule.replace(content, isTitle: isTitle);

      // 计算差异
      final diff = _calculateDiff(content, replacedContent, rule);

      // 统计匹配次数
      final matchCount = rule.countMatches(content, isTitle: isTitle);

      return ReplacePreviewResult(
        rule: rule,
        diff: diff,
        matchCount: matchCount,
      );
    } catch (e) {
      AppLogger.instance.debug(
        '[ReplacePreviewService] 预览失败: ${rule.name}, $e',
      );
      return ReplacePreviewResult(
        rule: rule,
        diff: ReplaceDiff(original: content, replaced: content, positions: []),
        matchCount: 0,
      );
    }
  }

  /// 预览多个规则的逐步替换效果
  ///
  /// 返回每个规则应用后的预览结果
  List<ReplacePreviewResult> previewRulesSequentially(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) {
    final results = <ReplacePreviewResult>[];
    String currentContent = content;

    for (final rule in rules) {
      final result = previewRule(currentContent, rule, isTitle: isTitle);
      results.add(result);
      currentContent = result.diff.replaced;
    }

    return results;
  }

  /// 预览所有规则的最终效果
  ///
  /// 返回应用所有规则后的最终对比
  ReplaceDiff previewFinalResult(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) {
    String replacedContent = content;

    for (final rule in rules) {
      try {
        replacedContent = rule.replace(replacedContent, isTitle: isTitle);
      } catch (e) {
        AppLogger.instance.debug(
          '[ReplacePreviewService] 规则应用失败: ${rule.name}, $e',
        );
      }
    }

    return _calculateDiff(content, replacedContent, null);
  }

  /// 计算文本差异
  ///
  /// [original] 原始文本
  /// [replaced] 替换后的文本
  /// [rule] 应用的规则（用于精确匹配）
  ReplaceDiff _calculateDiff(
    String original,
    String replaced,
    ReplaceRule? rule,
  ) {
    if (original == replaced) {
      return ReplaceDiff(original: original, replaced: replaced, positions: []);
    }

    final positions = <DiffPosition>[];

    // 如果提供了规则，使用规则进行精确匹配
    if (rule != null && rule.isRegex) {
      try {
        final regex = RegExp(rule.pattern, multiLine: true);
        final matches = regex.allMatches(original);

        int offset = 0;
        for (final match in matches) {
          final originalStart = match.start;
          final originalEnd = match.end;
          final originalText = match.group(0) ?? '';

          // 计算替换后的文本
          final replacedText = originalText.replaceAll(regex, rule.replacement);

          // 计算替换后的位置（考虑之前的偏移）
          final replacedStart = originalStart + offset;
          final replacedEnd = replacedStart + replacedText.length;

          positions.add(
            DiffPosition(
              originalStart: originalStart,
              originalEnd: originalEnd,
              replacedStart: replacedStart,
              replacedEnd: replacedEnd,
              originalText: originalText,
              replacedText: replacedText,
            ),
          );

          // 更新偏移量
          offset += replacedText.length - originalText.length;
        }
      } catch (e) {
        AppLogger.instance.debug('[ReplacePreviewService] 正则匹配失败: $e');
      }
    } else if (rule != null && !rule.isRegex) {
      // 普通文本替换
      final pattern = rule.pattern;
      final replacement = rule.replacement;

      int startIndex = 0;
      int offset = 0;

      while (true) {
        final index = original.indexOf(pattern, startIndex);
        if (index == -1) break;

        final originalStart = index;
        final originalEnd = index + pattern.length;

        final replacedStart = originalStart + offset;
        final replacedEnd = replacedStart + replacement.length;

        positions.add(
          DiffPosition(
            originalStart: originalStart,
            originalEnd: originalEnd,
            replacedStart: replacedStart,
            replacedEnd: replacedEnd,
            originalText: pattern,
            replacedText: replacement,
          ),
        );

        offset += replacement.length - pattern.length;
        startIndex = originalEnd;
      }
    } else {
      // 没有规则信息，进行简单的字符级别差异比较
      positions.addAll(_simpleCharDiff(original, replaced));
    }

    return ReplaceDiff(
      original: original,
      replaced: replaced,
      positions: positions,
    );
  }

  /// 简单的字符级别差异比较
  List<DiffPosition> _simpleCharDiff(String original, String replaced) {
    final positions = <DiffPosition>[];
    int i = 0, j = 0;

    while (i < original.length || j < replaced.length) {
      if (i < original.length &&
          j < replaced.length &&
          original[i] == replaced[j]) {
        i++;
        j++;
        continue;
      }

      // 找到不同的区域
      final originalStart = i;
      final replacedStart = j;

      // 向前扫描找到相同的字符
      while (i < original.length &&
          j < replaced.length &&
          original[i] != replaced[j]) {
        // 简单策略：逐个字符比较
        if (i + 1 < original.length && original[i + 1] == replaced[j]) {
          i++;
          break;
        } else if (j + 1 < replaced.length && original[i] == replaced[j + 1]) {
          j++;
          break;
        } else {
          i++;
          j++;
        }
      }

      if (originalStart != i || replacedStart != j) {
        positions.add(
          DiffPosition(
            originalStart: originalStart,
            originalEnd: i,
            replacedStart: replacedStart,
            replacedEnd: j,
            originalText: original.substring(
              originalStart,
              i.clamp(0, original.length),
            ),
            replacedText: replaced.substring(
              replacedStart,
              j.clamp(0, replaced.length),
            ),
          ),
        );
      }
    }

    return positions;
  }

  /// 生成带高亮的HTML预览
  ///
  /// [diff] 差异信息
  /// [highlightOriginal] 是否高亮原始文本
  String generateHighlightedHtml(
    ReplaceDiff diff, {
    bool highlightOriginal = true,
  }) {
    final text = highlightOriginal ? diff.original : diff.replaced;
    final positions = diff.positions;

    if (positions.isEmpty) {
      return _escapeHtml(text);
    }

    final buffer = StringBuffer();
    int lastIndex = 0;

    for (final pos in positions) {
      final start = highlightOriginal ? pos.originalStart : pos.replacedStart;
      final end = highlightOriginal ? pos.originalEnd : pos.replacedEnd;

      // 添加未高亮的文本
      if (lastIndex < start) {
        buffer.write(_escapeHtml(text.substring(lastIndex, start)));
      }

      // 添加高亮的文本
      final highlightText = text.substring(start, end.clamp(0, text.length));
      final cssClass = highlightOriginal
          ? 'original-highlight'
          : 'replaced-highlight';
      buffer.write(
        '<span class="$cssClass">${_escapeHtml(highlightText)}</span>',
      );

      lastIndex = end;
    }

    // 添加剩余文本
    if (lastIndex < text.length) {
      buffer.write(_escapeHtml(text.substring(lastIndex)));
    }

    return buffer.toString();
  }

  /// HTML转义
  String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;')
        .replaceAll('\n', '<br>');
  }
}
