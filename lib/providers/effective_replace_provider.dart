import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/replace/replace_preview_service.dart';

/// 有效替换Provider
///
/// 管理阅读器中的有效替换规则状态，包括：
/// - 加载当前生效的规则
/// - 临时启用/禁用规则
/// - 规则匹配统计
/// - 内容预览
class EffectiveReplaceProvider extends ChangeNotifier {
  final EffectiveReplaceService _effectiveService =
      EffectiveReplaceService.instance;
  final ReplacePreviewService _previewService = ReplacePreviewService.instance;

  // 当前书籍信息
  String _currentBookUrl = '';
  String _currentBookName = '';
  String _currentBookAuthor = '';
  int _currentChapterIndex = -1;

  // 生效的规则列表
  List<ReplaceRule> _effectiveRules = [];

  // 规则匹配统计
  Map<int, int> _ruleMatchCounts = {};

  // 当前章节内容（用于预览）
  String _currentContent = '';

  // 加载状态
  bool _isLoading = false;
  String? _error;

  // Getters
  List<ReplaceRule> get effectiveRules => List.unmodifiable(_effectiveRules);
  Map<int, int> get ruleMatchCounts => Map.unmodifiable(_ruleMatchCounts);
  String get currentBookUrl => _currentBookUrl;
  String get currentBookName => _currentBookName;
  String get currentBookAuthor => _currentBookAuthor;
  int get currentChapterIndex => _currentChapterIndex;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // 统计信息
  int get totalEffectiveRules => _effectiveRules.length;
  int get totalMatches =>
      _ruleMatchCounts.values.fold(0, (sum, count) => sum + count);

  /// 加载生效的规则
  ///
  /// [bookUrl] 书籍URL
  /// [bookName] 书籍名称
  /// [bookAuthor] 书籍作者
  /// [chapterIndex] 章节索引
  /// [content] 章节内容（用于统计匹配）
  Future<void> loadEffectiveRules({
    required String bookUrl,
    required String bookName,
    required String bookAuthor,
    int? chapterIndex,
    String? content,
  }) async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      _currentBookUrl = bookUrl;
      _currentBookName = bookName;
      _currentBookAuthor = bookAuthor;
      _currentChapterIndex = chapterIndex ?? -1;
      _currentContent = content ?? '';

      // 获取生效的规则
      _effectiveRules = await _effectiveService.getEffectiveRules(
        bookUrl: bookUrl,
        chapterIndex: chapterIndex,
        bookName: bookName,
        bookAuthor: bookAuthor,
      );

      // 如果有内容，统计匹配次数
      if (content != null && content.isNotEmpty) {
        _ruleMatchCounts = _effectiveService.getRuleMatchStats(
          content,
          _effectiveRules,
          isTitle: false,
        );
      } else {
        _ruleMatchCounts.clear();
      }

      _isLoading = false;
      AppLogger.instance.debug(
        '[EffectiveReplaceProvider] 加载完成: ${_effectiveRules.length} 条规则',
      );
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      AppLogger.instance.debug('[EffectiveReplaceProvider] 加载失败: $e');
    }
    notifyListeners();
  }

  /// 更新当前内容并重新统计
  ///
  /// [content] 新的章节内容
  void updateContent(String content) {
    _currentContent = content;

    if (content.isNotEmpty && _effectiveRules.isNotEmpty) {
      _ruleMatchCounts = _effectiveService.getRuleMatchStats(
        content,
        _effectiveRules,
        isTitle: false,
      );
      notifyListeners();
    }
  }

  /// 临时切换规则状态
  ///
  /// [ruleId] 规则ID
  void toggleRuleTemporary(int ruleId) {
    final rule = _effectiveRules.firstWhere(
      (r) => r.id == ruleId,
      orElse: () => throw Exception('规则不存在: $ruleId'),
    );

    _effectiveService.toggleRuleTemporary(ruleId, rule.isEnabled);

    // 重新加载规则列表
    _refreshRules();
  }

  /// 临时启用规则
  void temporaryEnableRule(int ruleId) {
    _effectiveService.temporaryEnableRule(ruleId);
    _refreshRules();
  }

  /// 临时禁用规则
  void temporaryDisableRule(int ruleId) {
    _effectiveService.temporaryDisableRule(ruleId);
    _refreshRules();
  }

  /// 检查规则是否被临时禁用
  bool isTemporaryDisabled(int ruleId) {
    return _effectiveService.isTemporaryDisabled(ruleId);
  }

  /// 检查规则是否被临时启用
  bool isTemporaryEnabled(int ruleId) {
    return _effectiveService.isTemporaryEnabled(ruleId);
  }

  /// 获取规则的有效状态
  bool getRuleEffectiveStatus(ReplaceRule rule) {
    return _effectiveService.getRuleEffectiveStatus(rule);
  }

  /// 刷新规则列表
  Future<void> _refreshRules() async {
    if (_currentBookUrl.isEmpty) return;

    await loadEffectiveRules(
      bookUrl: _currentBookUrl,
      bookName: _currentBookName,
      bookAuthor: _currentBookAuthor,
      chapterIndex: _currentChapterIndex,
      content: _currentContent,
    );
  }

  /// 重置所有临时状态
  void resetTemporaryStates() {
    _effectiveService.resetTemporaryStates();
    _refreshRules();
  }

  /// 获取应用规则后的内容
  String getReplacedContent(String originalContent, {bool isTitle = false}) {
    return _effectiveService.applyReplaceRules(
      originalContent,
      _effectiveRules,
      isTitle: isTitle,
    );
  }

  /// 预览单个规则的效果
  ReplacePreviewResult previewRule(ReplaceRule rule, {bool isTitle = false}) {
    return _previewService.previewRule(_currentContent, rule, isTitle: isTitle);
  }

  /// 预览所有规则的逐步效果
  List<ReplacePreviewResult> previewRulesSequentially({bool isTitle = false}) {
    return _previewService.previewRulesSequentially(
      _currentContent,
      _effectiveRules,
      isTitle: isTitle,
    );
  }

  /// 预览最终替换效果
  ReplaceDiff previewFinalResult({bool isTitle = false}) {
    return _previewService.previewFinalResult(
      _currentContent,
      _effectiveRules,
      isTitle: isTitle,
    );
  }

  /// 获取规则分组统计
  Map<String, int> getGroupStats() {
    final stats = <String, int>{};

    for (final rule in _effectiveRules) {
      final group = rule.group ?? '未分组';
      stats[group] = (stats[group] ?? 0) + 1;
    }

    return stats;
  }

  /// 按分组获取规则
  List<ReplaceRule> getRulesByGroup(String? group) {
    if (group == null) {
      return _effectiveRules;
    }

    return _effectiveRules.where((rule) => rule.group == group).toList();
  }

  /// 获取全局规则
  List<ReplaceRule> getGlobalRules() {
    return _effectiveRules
        .where((rule) => rule.scope == null || rule.scope!.isEmpty)
        .toList();
  }

  /// 获取书籍专用规则
  List<ReplaceRule> getBookSpecificRules() {
    return _effectiveRules
        .where((rule) => rule.scope != null && rule.scope!.isNotEmpty)
        .toList();
  }

  /// 刷新规则（从规则管理页返回时调用）
  Future<void> refreshRules() async {
    await _refreshRules();
  }

  /// 清除错误
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// 获取临时状态统计
  Map<String, dynamic> getTemporaryStateStats() {
    return _effectiveService.getTemporaryStateStats();
  }

  @override
  void dispose() {
    // 退出时重置临时状态
    _effectiveService.resetTemporaryStates();
    super.dispose();
  }
}
