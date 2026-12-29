import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/models/dict_query_history.dart';
import 'package:legado_ios/repositories/dict_rule_repository.dart';
import 'package:legado_ios/repositories/dict_query_history_repository.dart';
import 'package:legado_ios/services/dict/dict_service.dart';

/// Dictionary provider for state management
class DictProvider extends ChangeNotifier {
  final DictRuleRepository _dictRuleRepository = DictRuleRepository();
  final DictQueryHistoryRepository _queryHistoryRepository =
      DictQueryHistoryRepository();
  late final DictService _dictService;

  List<DictRule> _dictRules = [];
  List<DictQueryHistory> _queryHistory = [];
  bool _isLoading = false;
  bool _isQuerying = false;
  String? _error;
  String? _currentWord;
  Map<String, String> _queryResults = {};

  DictProvider() {
    _dictService = DictService(_dictRuleRepository, _queryHistoryRepository);
  }

  // Getters
  List<DictRule> get dictRules => _dictRules;
  List<DictRule> get enabledDictRules =>
      _dictRules.where((rule) => rule.enabled).toList();
  List<DictQueryHistory> get queryHistory => _queryHistory;
  bool get isLoading => _isLoading;
  bool get isQuerying => _isQuerying;
  String? get error => _error;
  String? get currentWord => _currentWord;
  Map<String, String> get queryResults => _queryResults;

  /// Load all dictionary rules
  Future<void> loadDictRules() async {
    _setLoading(true);
    try {
      _dictRules = await _dictRuleRepository.getAllDictRules();
      _error = null;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('加载词典规则失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// Add dictionary rule
  Future<void> addDictRule(DictRule rule) async {
    try {
      await _dictRuleRepository.insertOrUpdateDictRule(rule);
      _dictRules.add(rule);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('添加词典规则失败: $e');
      notifyListeners();
    }
  }

  /// Update dictionary rule
  Future<void> updateDictRule(DictRule rule) async {
    try {
      await _dictRuleRepository.updateDictRule(rule);
      final index = _dictRules.indexWhere((r) => r.name == rule.name);
      if (index != -1) {
        _dictRules[index] = rule;
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('更新词典规则失败: $e');
      notifyListeners();
    }
  }

  /// Delete dictionary rule
  Future<void> deleteDictRule(String name) async {
    try {
      await _dictRuleRepository.deleteDictRule(name);
      _dictRules.removeWhere((rule) => rule.name == name);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('删除词典规则失败: $e');
      notifyListeners();
    }
  }

  /// Toggle dictionary rule enabled state
  Future<void> toggleDictRuleEnabled(String name) async {
    try {
      final rule = _dictRules.firstWhere((r) => r.name == name);
      final updatedRule = rule.copyWith(enabled: !rule.enabled);
      await updateDictRule(updatedRule);
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('切换词典规则状态失败: $e');
      notifyListeners();
    }
  }

  /// Reorder dictionary rules
  Future<void> reorderDictRules(int oldIndex, int newIndex) async {
    try {
      if (newIndex > oldIndex) {
        newIndex -= 1;
      }

      final rule = _dictRules.removeAt(oldIndex);
      _dictRules.insert(newIndex, rule);

      // Update sort numbers
      final orderedNames = _dictRules.map((r) => r.name).toList();
      await _dictRuleRepository.reorderDictRules(orderedNames);

      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('重排序词典规则失败: $e');
      notifyListeners();
    }
  }

  /// Lookup word in a specific dictionary
  Future<String?> lookupWord(String word, DictRule dictRule) async {
    _setQuerying(true);
    _currentWord = word;
    _error = null;

    try {
      final result = await _dictService.lookup(dictRule, word);
      _queryResults[dictRule.name] = result;
      notifyListeners();
      return result;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('查询词典失败: $e');
      notifyListeners();
      return null;
    } finally {
      _setQuerying(false);
    }
  }

  /// Lookup word in all enabled dictionaries
  Future<Map<String, String>> lookupWordInAll(String word) async {
    _setQuerying(true);
    _currentWord = word;
    _error = null;
    _queryResults.clear();

    try {
      final rules = enabledDictRules;
      if (rules.isEmpty) {
        throw Exception('没有启用的词典');
      }

      _queryResults = await _dictService.lookupMultiple(word, dictRules: rules);
      notifyListeners();
      return _queryResults;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('查询所有词典失败: $e');
      notifyListeners();
      return {};
    } finally {
      _setQuerying(false);
    }
  }

  /// Lookup word in all enabled dictionaries in parallel
  Future<Map<String, String>> lookupWordInAllParallel(String word) async {
    _setQuerying(true);
    _currentWord = word;
    _error = null;
    _queryResults.clear();

    try {
      final rules = enabledDictRules;
      if (rules.isEmpty) {
        throw Exception('没有启用的词典');
      }

      _queryResults = await _dictService.lookupParallel(word, dictRules: rules);
      notifyListeners();
      return _queryResults;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('并行查询所有词典失败: $e');
      notifyListeners();
      return {};
    } finally {
      _setQuerying(false);
    }
  }

  /// Test dictionary rule
  Future<(bool, int, String?)> testDictRule(
    DictRule dictRule, {
    String testWord = 'test',
  }) async {
    return await _dictService.testDictRule(dictRule, testWord: testWord);
  }

  /// Load query history
  Future<void> loadQueryHistory({int? limit}) async {
    _setLoading(true);
    try {
      _queryHistory = await _dictService.getQueryHistory(limit: limit);
      _error = null;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('加载查询历史失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// Get recent queries
  Future<List<DictQueryHistory>> getRecentQueries({int limit = 20}) async {
    return await _dictService.getRecentQueries(limit: limit);
  }

  /// Search query history
  Future<List<DictQueryHistory>> searchQueryHistory(String keyword) async {
    return await _dictService.searchQueryHistory(keyword);
  }

  /// 删除单条查询历史
  Future<bool> deleteQueryHistoryItem(String word) async {
    try {
      await _queryHistoryRepository.deleteQueryHistory(word);
      await loadQueryHistory();
      return true;
    } catch (e) {
      _error = '删除历史记录失败: $e';
      notifyListeners();
      return false;
    }
  }

  /// Clear query history
  Future<void> clearQueryHistory() async {
    try {
      await _dictService.clearQueryHistory();
      _queryHistory.clear();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('清空查询历史失败: $e');
      notifyListeners();
    }
  }

  /// Delete old query history
  Future<int> deleteOldQueryHistory({int days = 30}) async {
    try {
      final count = await _dictService.deleteOldQueryHistory(days: days);
      await loadQueryHistory();
      return count;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('删除旧查询历史失败: $e');
      notifyListeners();
      return 0;
    }
  }

  /// Import dictionary rules from JSON
  Future<void> importDictRules(List<Map<String, dynamic>> jsonList) async {
    try {
      _setLoading(true);
      final rules = jsonList.map((json) => DictRule.fromJson(json)).toList();
      await _dictRuleRepository.insertOrUpdateDictRules(rules);
      await loadDictRules();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('导入词典规则失败: $e');
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  /// Export dictionary rules to JSON
  List<Map<String, dynamic>> exportDictRules() {
    return _dictRules.map((rule) => rule.toJson()).toList();
  }

  /// Export enabled dictionary rules only
  List<Map<String, dynamic>> exportEnabledDictRules() {
    return enabledDictRules.map((rule) => rule.toJson()).toList();
  }

  /// Search dictionary rules
  List<DictRule> searchDictRules(String keyword) {
    if (keyword.isEmpty) return _dictRules;

    return _dictRules.where((rule) {
      return rule.name.toLowerCase().contains(keyword.toLowerCase()) ||
          rule.urlRule.toLowerCase().contains(keyword.toLowerCase());
    }).toList();
  }

  /// Enable all dictionary rules
  Future<void> enableAllDictRules() async {
    try {
      final names = _dictRules.map((r) => r.name).toList();
      await _dictRuleRepository.setDictRulesEnabled(names, true);
      await loadDictRules();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('启用所有词典失败: $e');
      notifyListeners();
    }
  }

  /// Disable all dictionary rules
  Future<void> disableAllDictRules() async {
    try {
      final names = _dictRules.map((r) => r.name).toList();
      await _dictRuleRepository.setDictRulesEnabled(names, false);
      await loadDictRules();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('禁用所有词典失败: $e');
      notifyListeners();
    }
  }

  /// Delete all dictionary rules
  Future<void> deleteAllDictRules() async {
    try {
      await _dictRuleRepository.deleteAllDictRules();
      _dictRules.clear();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('删除所有词典失败: $e');
      notifyListeners();
    }
  }

  /// Get dictionary statistics
  Future<Map<String, int>> getDictStatistics() async {
    return await _dictRuleRepository.getDictRuleStatistics();
  }

  /// Clear current query results
  void clearQueryResults() {
    _queryResults.clear();
    _currentWord = null;
    _error = null;
    notifyListeners();
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void _setQuerying(bool querying) {
    _isQuerying = querying;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
