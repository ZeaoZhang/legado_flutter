import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/services/reading/replace_service.dart';
import 'package:legado_ios/utils/chapter_text_formatter.dart';

/// 有效替换服务
///
/// 负责管理当前生效的替换规则，包括：
/// - 根据书籍和章节获取适用的规则
/// - 临时启用/禁用规则
/// - 规则优先级排序
/// - 应用替换规则到内容
class EffectiveReplaceService {
  static EffectiveReplaceService? _instance;

  // 临时禁用的规则ID集合（阅读会话期间）
  final Set<int> _temporaryDisabledRules = {};

  // 临时启用的规则ID集合（阅读会话期间）
  final Set<int> _temporaryEnabledRules = {};

  static EffectiveReplaceService get instance {
    _instance ??= EffectiveReplaceService._();
    return _instance!;
  }

  EffectiveReplaceService._();

  /// 获取当前生效的替换规则
  ///
  /// [bookUrl] 书籍URL（可选，用于书籍级别规则）
  /// [chapterIndex] 章节索引（可选，用于章节级别规则）
  /// [bookName] 书籍名称
  /// [bookAuthor] 书籍作者
  Future<List<ReplaceRule>> getEffectiveRules({
    String? bookUrl,
    int? chapterIndex,
    required String bookName,
    required String bookAuthor,
  }) async {
    // 获取所有适用的规则
    var rules = ReplaceService().getApplicableRules(
      bookName,
      bookAuthor,
      enabledOnly: false, // 获取所有规则，稍后处理启用状态
    );

    // 应用临时状态
    rules = rules.where((rule) {
      // 如果规则被临时禁用，过滤掉
      if (_temporaryDisabledRules.contains(rule.id)) {
        return false;
      }

      // 如果规则被临时启用，保留
      if (_temporaryEnabledRules.contains(rule.id)) {
        return true;
      }

      // 否则根据规则本身的启用状态决定
      return rule.isEnabled;
    }).toList();

    // 按优先级排序（order越小优先级越高）
    rules.sort((a, b) => a.order.compareTo(b.order));

    AppLogger.instance.debug(
      '[EffectiveReplaceService] 生效规则数: ${rules.length}',
    );
    return rules;
  }

  /// 应用替换规则到文本
  ///
  /// [content] 原始文本内容
  /// [rules] 要应用的规则列表
  /// [isTitle] 是否为标题（影响scopeTitle/scopeContent）
  String applyReplaceRules(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) {
    if (content.isEmpty || rules.isEmpty) {
      return content;
    }

    String result = content;

    for (final rule in rules) {
      try {
        result = rule.replace(result, isTitle: isTitle);
      } catch (e) {
        AppLogger.instance.debug(
          '[EffectiveReplaceService] 规则应用失败: ${rule.name}, $e',
        );
      }
    }

    return result;
  }

  /// 生成与阅读分页一致的最终显示正文。
  ///
  /// 搜索命中偏移必须使用这里的坐标：分页在应用替换规则后还会补齐
  /// 首段缩进，两步都可能改变字符串长度。
  String prepareDisplayContent(String content, List<ReplaceRule> rules) {
    return ChapterTextFormatter.ensureFirstParagraphIndent(
      applyReplaceRules(content, rules),
    );
  }

  /// 临时启用规则
  ///
  /// 在当前阅读会话中临时启用一个已禁用的规则
  void temporaryEnableRule(int ruleId) {
    _temporaryEnabledRules.add(ruleId);
    _temporaryDisabledRules.remove(ruleId);
    AppLogger.instance.debug('[EffectiveReplaceService] 临时启用规则: $ruleId');
  }

  /// 临时禁用规则
  ///
  /// 在当前阅读会话中临时禁用一个已启用的规则
  void temporaryDisableRule(int ruleId) {
    _temporaryDisabledRules.add(ruleId);
    _temporaryEnabledRules.remove(ruleId);
    AppLogger.instance.debug('[EffectiveReplaceService] 临时禁用规则: $ruleId');
  }

  /// 切换规则的临时状态
  ///
  /// [ruleId] 规则ID
  /// [originalEnabled] 规则原始启用状态
  void toggleRuleTemporary(int ruleId, bool originalEnabled) {
    if (originalEnabled) {
      // 原本启用，切换为临时禁用
      if (_temporaryDisabledRules.contains(ruleId)) {
        _temporaryDisabledRules.remove(ruleId);
      } else {
        temporaryDisableRule(ruleId);
      }
    } else {
      // 原本禁用，切换为临时启用
      if (_temporaryEnabledRules.contains(ruleId)) {
        _temporaryEnabledRules.remove(ruleId);
      } else {
        temporaryEnableRule(ruleId);
      }
    }
  }

  /// 检查规则是否被临时禁用
  bool isTemporaryDisabled(int ruleId) {
    return _temporaryDisabledRules.contains(ruleId);
  }

  /// 检查规则是否被临时启用
  bool isTemporaryEnabled(int ruleId) {
    return _temporaryEnabledRules.contains(ruleId);
  }

  /// 获取规则的当前有效状态
  ///
  /// 考虑临时状态和原始状态
  bool getRuleEffectiveStatus(ReplaceRule rule) {
    if (_temporaryDisabledRules.contains(rule.id)) {
      return false;
    }
    if (_temporaryEnabledRules.contains(rule.id)) {
      return true;
    }
    return rule.isEnabled;
  }

  /// 获取规则匹配统计
  ///
  /// 返回每个规则在内容中的匹配次数
  Map<int, int> getRuleMatchStats(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) {
    final stats = <int, int>{};

    for (final rule in rules) {
      try {
        final count = rule.countMatches(content, isTitle: isTitle);
        stats[rule.id] = count;
      } catch (e) {
        AppLogger.instance.debug(
          '[EffectiveReplaceService] 统计匹配失败: ${rule.name}, $e',
        );
        stats[rule.id] = 0;
      }
    }

    return stats;
  }

  /// 获取规则应用结果详情
  ///
  /// 返回应用每个规则前后的文本对比
  List<RuleApplicationResult> getDetailedApplicationResults(
    String content,
    List<ReplaceRule> rules, {
    bool isTitle = false,
  }) {
    final results = <RuleApplicationResult>[];
    String currentContent = content;

    for (final rule in rules) {
      try {
        final beforeContent = currentContent;
        final afterContent = rule.replace(currentContent, isTitle: isTitle);
        final hasChange = beforeContent != afterContent;

        results.add(
          RuleApplicationResult(
            rule: rule,
            beforeText: beforeContent,
            afterText: afterContent,
            hasChange: hasChange,
            matchCount: rule.countMatches(beforeContent, isTitle: isTitle),
          ),
        );

        currentContent = afterContent;
      } catch (e) {
        AppLogger.instance.debug(
          '[EffectiveReplaceService] 规则应用失败: ${rule.name}, $e',
        );
        results.add(
          RuleApplicationResult(
            rule: rule,
            beforeText: currentContent,
            afterText: currentContent,
            hasChange: false,
            matchCount: 0,
            error: e.toString(),
          ),
        );
      }
    }

    return results;
  }

  /// 重置所有临时状态
  ///
  /// 通常在退出阅读器或切换书籍时调用
  void resetTemporaryStates() {
    _temporaryDisabledRules.clear();
    _temporaryEnabledRules.clear();
    AppLogger.instance.debug('[EffectiveReplaceService] 已重置所有临时状态');
  }

  /// 获取临时状态统计
  Map<String, dynamic> getTemporaryStateStats() {
    return {
      'temporaryDisabled': _temporaryDisabledRules.length,
      'temporaryEnabled': _temporaryEnabledRules.length,
      'temporaryDisabledIds': _temporaryDisabledRules.toList(),
      'temporaryEnabledIds': _temporaryEnabledRules.toList(),
    };
  }
}

/// 规则应用结果
class RuleApplicationResult {
  /// 应用的规则
  final ReplaceRule rule;

  /// 应用前的文本
  final String beforeText;

  /// 应用后的文本
  final String afterText;

  /// 是否有变化
  final bool hasChange;

  /// 匹配次数
  final int matchCount;

  /// 错误信息（如果有）
  final String? error;

  const RuleApplicationResult({
    required this.rule,
    required this.beforeText,
    required this.afterText,
    required this.hasChange,
    required this.matchCount,
    this.error,
  });

  /// 是否成功
  bool get isSuccess => error == null;

  /// 获取变化摘要
  String getChangeSummary() {
    if (!hasChange) {
      return '无变化';
    }

    final beforeLength = beforeText.length;
    final afterLength = afterText.length;
    final diff = afterLength - beforeLength;

    if (diff > 0) {
      return '增加 $diff 字符';
    } else if (diff < 0) {
      return '减少 ${-diff} 字符';
    } else {
      return '字符数不变';
    }
  }
}
