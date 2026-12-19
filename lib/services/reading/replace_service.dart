import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/utils/logger.dart';
// import 'package:legado_ios/utils/app_logger.dart';
// import 'package:legado_ios/utils/text_utils.dart';

/// 替换任务
class ReplaceService {
  ReplaceService._internal() {
    _loadRules();
  }

  static final ReplaceService _instance = ReplaceService._internal();

  factory ReplaceService() {
    return _instance;
  }

  final Map<int, ReplaceRule> _rules = {};
  final StreamController<List<ReplaceRule>> _rulesController =
      StreamController.broadcast();
  final ReplaceRuleRepository _repository = ReplaceRuleRepository.instance;

  // Performance statistics
  int _totalReplacements = 0;
  int _totalExecutionTime = 0;
  final Map<int, int> _ruleUsageCount = {};

  /// 规则列表变化流
  Stream<List<ReplaceRule>> get rulesStream => _rulesController.stream;

  /// 获取所有规则
  List<ReplaceRule> getAllRules({bool enabledOnly = false}) {
    List<ReplaceRule> rules = _rules.values.toList();

    if (enabledOnly) {
      rules = rules.where((rule) => rule.isEnabled).toList();
    }

    // 按order字段排序
    rules.sort((a, b) => a.order.compareTo(b.order));
    return rules;
  }

  /// 根据分组获取规则
  List<ReplaceRule> getRulesByGroup(String group, {bool enabledOnly = false}) {
    return getAllRules(
      enabledOnly: enabledOnly,
    ).where((rule) => rule.group == group).toList();
  }

  /// 获取适用于指定书籍的规则
  List<ReplaceRule> getApplicableRules(
    String bookName,
    String bookAuthor, {
    bool enabledOnly = true,
  }) {
    return getAllRules(
      enabledOnly: enabledOnly,
    ).where((rule) => rule.isApplicableToBook(bookName, bookAuthor)).toList();
  }

  /// 添加规则
  Future<bool> addRule(ReplaceRule rule) async {
    try {
      if (!rule.isValid()) {
        AppLogger.instance.debug('[ReplaceService] 规则无效: ${rule.name}');
        return false;
      }

      _rules[rule.id] = rule;
      await _saveRules();
      _notifyRulesChanged();

      AppLogger.instance.debug('[ReplaceService] 添加规则成功: ${rule.name}');
      return true;
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] Error in addRule: $e');
      return false;
    }
  }

  /// 更新规则
  Future<bool> updateRule(ReplaceRule rule) async {
    try {
      if (!_rules.containsKey(rule.id)) {
        AppLogger.instance.debug('[ReplaceService] 规则不存在: ${rule.id}');
        return false;
      }

      if (!rule.isValid()) {
        AppLogger.instance.debug('[ReplaceService] 规则无效: ${rule.name}');
        return false;
      }

      _rules[rule.id] = rule;
      await _saveRules();
      _notifyRulesChanged();

      AppLogger.instance.debug('[ReplaceService] 更新规则成功: ${rule.name}');
      return true;
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] 更新规则失败: $e');
      return false;
    }
  }

  /// 删除规则
  Future<bool> deleteRule(int id) async {
    try {
      final rule = _rules.remove(id);
      if (rule == null) {
        AppLogger.instance.debug('[ReplaceService] 规则不存在: $id');
        return false;
      }

      _ruleUsageCount.remove(id);
      await _saveRules();
      _notifyRulesChanged();

      AppLogger.instance.debug('[ReplaceService] 删除规则成功: ${rule.name}');
      return true;
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] 删除规则失败: $e');
      return false;
    }
  }

  /// 批量删除规则
  Future<int> deleteRules(List<int> ids) async {
    int deletedCount = 0;

    for (final id in ids) {
      if (_rules.containsKey(id)) {
        _rules.remove(id);
        _ruleUsageCount.remove(id);
        deletedCount++;
      }
    }

    if (deletedCount > 0) {
      await _saveRules();
      _notifyRulesChanged();
      AppLogger.instance.debug('[ReplaceService] 批量删除规则成功: $deletedCount 个');
    }

    return deletedCount;
  }

  /// 启用/禁用规则
  Future<bool> toggleRule(int id, bool enabled) async {
    final rule = _rules[id];
    if (rule == null) {
      return false;
    }

    final updatedRule = rule.copyWith(isEnabled: enabled);
    return await updateRule(updatedRule);
  }

  /// 批量启用/禁用规则
  Future<int> toggleRules(List<int> ids, bool enabled) async {
    int updatedCount = 0;

    for (final id in ids) {
      final rule = _rules[id];
      if (rule != null) {
        _rules[id] = rule.copyWith(isEnabled: enabled);
        updatedCount++;
      }
    }

    if (updatedCount > 0) {
      await _saveRules();
      _notifyRulesChanged();
      AppLogger.instance.debug('[ReplaceService] 批量更新规则状态成功: $updatedCount 个');
    }

    return updatedCount;
  }

  /// 执行文本替换
  Future<ReplaceResult> replaceText(
    String text,
    String bookName,
    String bookAuthor, {
    bool isTitle = false,
    List<ReplaceRule>? customRules,
  }) async {
    final stopwatch = Stopwatch()..start();
    final appliedRules = <String>[];

    try {
      // 获取适用的规则
      final rules = customRules ?? getApplicableRules(bookName, bookAuthor);

      if (rules.isEmpty) {
        stopwatch.stop();
        return ReplaceResult(
          originalText: text,
          replacedText: text,
          appliedRules: appliedRules,
          executionTime: stopwatch.elapsed,
        );
      }

      String processedText = text;

      // 按顺序应用规则
      for (final rule in rules) {
        if (!rule.isEnabled) continue;

        try {
          final beforeReplace = processedText;

          // 执行替换，带超时控制
          processedText = await _replaceWithTimeout(
            processedText,
            rule,
            isTitle: isTitle,
            timeout: Duration(milliseconds: rule.validTimeoutMillisecond),
          );

          // 记录应用的规则
          if (beforeReplace != processedText) {
            appliedRules.add(rule.name);
            _ruleUsageCount[rule.id] = (_ruleUsageCount[rule.id] ?? 0) + 1;
          }
        } catch (e) {
          AppLogger.instance.error(
            '[ReplaceService] Error applying rules to title: $e',
          );
        }
      }

      stopwatch.stop();

      // 更新统计信息
      _totalReplacements++;
      _totalExecutionTime += stopwatch.elapsedMilliseconds;

      return ReplaceResult(
        originalText: text,
        replacedText: processedText,
        appliedRules: appliedRules,
        executionTime: stopwatch.elapsed,
      );
    } catch (e) {
      stopwatch.stop();
      AppLogger.instance.error('[ReplaceService] Error applying rules: $e');

      return ReplaceResult(
        originalText: text,
        replacedText: text,
        appliedRules: appliedRules,
        executionTime: stopwatch.elapsed,
      );
    }
  }

  /// 批量替换文本
  Future<List<ReplaceResult>> replaceTexts(
    List<String> texts,
    String bookName,
    String bookAuthor, {
    bool isTitle = false,
    int? concurrency,
  }) async {
    concurrency ??= 3;
    final rules = getApplicableRules(bookName, bookAuthor);

    if (rules.isEmpty) {
      return texts
          .map(
            (text) => ReplaceResult(
              originalText: text,
              replacedText: text,
              appliedRules: [],
              executionTime: Duration.zero,
            ),
          )
          .toList();
    }

    // 创建信号量控制并发
    final semaphore = Semaphore(concurrency);
    final futures = texts.map((text) async {
      await semaphore.acquire();
      try {
        return await replaceText(
          text,
          bookName,
          bookAuthor,
          isTitle: isTitle,
          customRules: rules,
        );
      } finally {
        semaphore.release();
      }
    }).toList();

    return await Future.wait(futures);
  }

  /// 在Isolate中执行替换（用于大文本处理）
  Future<ReplaceResult> replaceTextInIsolate(
    String text,
    String bookName,
    String bookAuthor, {
    bool isTitle = false,
  }) async {
    final rules = getApplicableRules(bookName, bookAuthor);

    if (rules.isEmpty) {
      return ReplaceResult(
        originalText: text,
        replacedText: text,
        appliedRules: [],
        executionTime: Duration.zero,
      );
    }

    final task = ReplaceTask(
      text: text,
      rules: rules,
      bookName: bookName,
      bookAuthor: bookAuthor,
      isTitle: isTitle,
    );

    try {
      final result = await Isolate.run(() => _performReplace(task));
      return result;
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] Isolate替换失败: $e');
      return ReplaceResult(
        originalText: text,
        replacedText: text,
        appliedRules: [],
        executionTime: Duration.zero,
      );
    }
  }

  /// 带超时控制的替换
  Future<String> _replaceWithTimeout(
    String text,
    ReplaceRule rule, {
    bool isTitle = false,
    required Duration timeout,
  }) async {
    return await Future.microtask(
      () => rule.replace(text, isTitle: isTitle),
    ).timeout(timeout, onTimeout: () => text);
  }

  /// 在Isolate中执行的替换函数
  static ReplaceResult _performReplace(ReplaceTask task) {
    final stopwatch = Stopwatch()..start();
    final appliedRules = <String>[];

    String processedText = task.text;

    for (final rule in task.rules) {
      if (!rule.isEnabled) continue;

      try {
        final beforeReplace = processedText;
        processedText = rule.replace(processedText, isTitle: task.isTitle);

        if (beforeReplace != processedText) {
          appliedRules.add(rule.name);
        }
      } catch (e) {
        // 在Isolate中不能使用AppLogger
        continue;
      }
    }

    stopwatch.stop();

    return ReplaceResult(
      originalText: task.text,
      replacedText: processedText,
      appliedRules: appliedRules,
      executionTime: stopwatch.elapsed,
    );
  }

  /// 获取规则统计信息
  Map<String, dynamic> getRuleStats() {
    final totalRules = _rules.length;
    final enabledRules = _rules.values.where((r) => r.isEnabled).length;
    final groupStats = <String, int>{};

    for (final rule in _rules.values) {
      final group = rule.group ?? '未分组';
      groupStats[group] = (groupStats[group] ?? 0) + 1;
    }

    return {
      'totalRules': totalRules,
      'enabledRules': enabledRules,
      'disabledRules': totalRules - enabledRules,
      'groupStats': groupStats,
      'totalReplacements': _totalReplacements,
      'avgExecutionTime': _totalReplacements > 0
          ? (_totalExecutionTime / _totalReplacements).round()
          : 0,
      'ruleUsageCount': _ruleUsageCount,
    };
  }

  /// 导出规则数据
  String exportRules({List<ReplaceRule>? rules}) {
    final data = rules ?? _rules.values.toList();
    final exportData = {
      'version': '1.0',
      'exportTime': DateTime.now().millisecondsSinceEpoch,
      'count': data.length,
      'rules': data.map((r) => r.toJson()).toList(),
    };

    return jsonEncode(exportData);
  }

  /// 导入规则数据
  Future<Map<String, dynamic>> importRules(
    String jsonData, {
    bool overwriteExisting = false,
  }) async {
    try {
      final data = jsonDecode(jsonData) as Map<String, dynamic>;
      final rulesData = data['rules'] as List<dynamic>;

      int importedCount = 0;
      int skippedCount = 0;
      int failedCount = 0;

      for (final ruleData in rulesData) {
        try {
          final rule = ReplaceRule.fromJson(ruleData as Map<String, dynamic>);

          if (_rules.containsKey(rule.id) && !overwriteExisting) {
            skippedCount++;
            continue;
          }

          if (!rule.isValid()) {
            failedCount++;
            continue;
          }

          _rules[rule.id] = rule;
          importedCount++;
        } catch (e) {
          failedCount++;
          AppLogger.instance.error('[ReplaceService] 导入规则失败: $e');
        }
      }

      if (importedCount > 0) {
        await _saveRules();
        _notifyRulesChanged();
      }

      return {
        'success': true,
        'imported': importedCount,
        'skipped': skippedCount,
        'failed': failedCount,
        'total': rulesData.length,
      };
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] 导入规则数据失败: $e');
      return {
        'success': false,
        'error': e.toString(),
        'imported': 0,
        'skipped': 0,
        'failed': 0,
        'total': 0,
      };
    }
  }

  /// 清空所有规则
  Future<void> clearAllRules() async {
    _rules.clear();
    _ruleUsageCount.clear();
    await _saveRules();
    _notifyRulesChanged();
    AppLogger.instance.debug('[ReplaceService] 已清空所有规则');
  }

  /// 加载规则数据
  Future<void> _loadRules() async {
    try {
      final rules = await _repository.getAllRules();
      _rules.clear();
      for (final rule in rules) {
        _rules[rule.id] = rule;
      }
      AppLogger.instance.debug('[ReplaceService] 规则数据加载完成: ${_rules.length} 个');
      _notifyRulesChanged();
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] Error getting rules: $e');
    }
  }

  /// 保存规则数据
  Future<void> _saveRules() async {
    try {
      // The repository handles persistence on add/update/delete.
      // This method is primarily for notifying changes after batch operations or initial load.
      AppLogger.instance.debug('[ReplaceService] 规则数据保存完成: ${_rules.length} 个');
    } catch (e) {
      AppLogger.instance.error('[ReplaceService] 保存规则数据失败: $e');
    }
  }

  /// 通知规则数据变化
  void _notifyRulesChanged() {
    final rules = getAllRules();
    _rulesController.add(rules);
  }

  /// 释放资源
  void dispose() {
    _rulesController.close();
  }
}

/// 信号量用于控制并发数量
class Semaphore {
  int _count;
  final List<Completer<void>> _waiters = [];

  Semaphore(this._count);

  Future<void> acquire() async {
    if (_count > 0) {
      _count--;
      return;
    }

    final completer = Completer<void>();
    _waiters.add(completer);
    return completer.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      final completer = _waiters.removeAt(0);
      completer.complete();
    } else {
      _count++;
    }
  }
}

class ReplaceResult {
  final String originalText;
  final String replacedText;
  final List<String> appliedRules;
  final Duration executionTime;

  ReplaceResult({
    required this.originalText,
    required this.replacedText,
    required this.appliedRules,
    required this.executionTime,
  });
}

class ReplaceTask {
  final String text;
  final List<ReplaceRule> rules;
  final String bookName;
  final String bookAuthor;
  final bool isTitle;

  ReplaceTask({
    required this.text,
    required this.rules,
    required this.bookName,
    required this.bookAuthor,
    required this.isTitle,
  });
}
