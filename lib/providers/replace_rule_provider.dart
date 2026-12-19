import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'dart:convert';

class ReplaceRuleProvider extends ChangeNotifier {
  final DatabaseService _databaseService;

  ReplaceRuleProvider({DatabaseService? databaseService})
    : _databaseService = databaseService ?? DatabaseService();

  // Replace rules list
  List<ReplaceRule> _replaceRules = [];
  List<ReplaceRule> _filteredRules = [];

  // Selection state
  Set<int> _selectedRules = {};
  bool _isSelecting = false;

  // Search and filter
  String _searchQuery = '';
  String? _selectedGroup;
  bool _showEnabledOnly = false;

  // Loading states
  bool _isLoading = true;
  String? _error;

  // Getters
  List<ReplaceRule> get replaceRules => List.unmodifiable(_filteredRules);
  Set<int> get selectedRules => Set.unmodifiable(_selectedRules);
  bool get isSelecting => _isSelecting;
  String get searchQuery => _searchQuery;
  String? get selectedGroup => _selectedGroup;
  bool get showEnabledOnly => _showEnabledOnly;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Statistics
  int get totalRules => _replaceRules.length;
  int get enabledRules => _replaceRules.where((rule) => rule.isEnabled).length;
  int get selectedCount => _selectedRules.length;

  // Groups
  List<String> get availableGroups {
    final groups = <String>{};
    for (final rule in _replaceRules) {
      if (rule.ruleGroup != null && rule.ruleGroup!.isNotEmpty) {
        groups.add(rule.ruleGroup!);
      }
    }
    return groups.toList()..sort();
  }

  // Initialize
  Future<void> initialize() async {
    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      await _loadReplaceRules();

      _isLoading = false;
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
    }
    notifyListeners();
  }

  Future<void> _loadReplaceRules() async {
    final ruleData = await _databaseService.getAllReplaceRules();
    _replaceRules = ruleData.map((data) => ReplaceRule.fromJson(data)).toList();
    _applyFilters();
  }

  void _applyFilters() {
    var filtered = _replaceRules.where((rule) {
      // Search query filter
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final matchesName = rule.name.toLowerCase().contains(query);
        final matchesPattern = rule.pattern.toLowerCase().contains(query);
        final matchesReplacement = rule.replacement.toLowerCase().contains(
          query,
        );
        final matchesGroup =
            rule.ruleGroup?.toLowerCase().contains(query) ?? false;

        if (!matchesName &&
            !matchesPattern &&
            !matchesReplacement &&
            !matchesGroup) {
          return false;
        }
      }

      // Group filter
      if (_selectedGroup != null) {
        if (rule.ruleGroup != _selectedGroup) {
          return false;
        }
      }

      // Enabled filter
      if (_showEnabledOnly && !rule.isEnabled) {
        return false;
      }

      return true;
    }).toList();

    // Sort by sort order, then by name
    filtered.sort((a, b) {
      if (a.sortOrder != b.sortOrder) {
        return a.sortOrder.compareTo(b.sortOrder);
      }
      return a.name.compareTo(b.name);
    });

    _filteredRules = filtered;
  }

  // Search and filter methods
  void setSearchQuery(String query) {
    if (_searchQuery != query) {
      _searchQuery = query;
      _applyFilters();
      notifyListeners();
    }
  }

  void setSelectedGroup(String? group) {
    if (_selectedGroup != group) {
      _selectedGroup = group;
      _applyFilters();
      notifyListeners();
    }
  }

  void setShowEnabledOnly(bool showEnabled) {
    if (_showEnabledOnly != showEnabled) {
      _showEnabledOnly = showEnabled;
      _applyFilters();
      notifyListeners();
    }
  }

  void clearFilters() {
    _searchQuery = '';
    _selectedGroup = null;
    _showEnabledOnly = false;
    _applyFilters();
    notifyListeners();
  }

  // Selection methods
  void toggleSelection() {
    _isSelecting = !_isSelecting;
    if (!_isSelecting) {
      _selectedRules.clear();
    }
    notifyListeners();
  }

  void selectRule(int ruleId) {
    _selectedRules.add(ruleId);
    notifyListeners();
  }

  void deselectRule(int ruleId) {
    _selectedRules.remove(ruleId);
    notifyListeners();
  }

  void toggleRuleSelection(int ruleId) {
    if (_selectedRules.contains(ruleId)) {
      _selectedRules.remove(ruleId);
    } else {
      _selectedRules.add(ruleId);
    }
    notifyListeners();
  }

  void selectAll() {
    _selectedRules.addAll(_filteredRules.map((r) => r.id));
    notifyListeners();
  }

  void selectNone() {
    _selectedRules.clear();
    notifyListeners();
  }

  void selectInverse() {
    final allIds = _filteredRules.map((r) => r.id).toSet();
    final newSelection = allIds.difference(_selectedRules);
    _selectedRules = newSelection;
    notifyListeners();
  }

  // Replace rule operations
  Future<void> addReplaceRule(ReplaceRule rule) async {
    try {
      await _databaseService.insertReplaceRule(rule.toJson());
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> updateReplaceRule(ReplaceRule rule) async {
    try {
      await _databaseService.updateReplaceRule(rule.toJson());
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteReplaceRule(int ruleId) async {
    try {
      await _databaseService.deleteReplaceRule(ruleId);
      await _loadReplaceRules();
      _selectedRules.remove(ruleId);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteSelectedRules() async {
    try {
      for (final ruleId in _selectedRules) {
        await _databaseService.deleteReplaceRule(ruleId);
      }
      await _loadReplaceRules();
      _selectedRules.clear();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> enableRule(int ruleId, bool enabled) async {
    try {
      final rule = _replaceRules.firstWhere((r) => r.id == ruleId);
      final updatedRule = rule.copyWith(isEnabled: enabled);
      await _databaseService.updateReplaceRule(updatedRule.toJson());
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> enableSelectedRules(bool enabled) async {
    try {
      for (final ruleId in _selectedRules) {
        await enableRule(ruleId, enabled);
      }
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // Group operations
  Future<void> setGroupForSelected(String? group) async {
    try {
      for (final ruleId in _selectedRules) {
        final rule = _replaceRules.firstWhere((r) => r.id == ruleId);
        final updatedRule = rule.copyWith(group: group);
        await _databaseService.updateReplaceRule(updatedRule.toJson());
      }
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // Import/Export
  Future<void> importReplaceRules(List<ReplaceRule> rules) async {
    try {
      for (final rule in rules) {
        await _databaseService.insertOrUpdateReplaceRule(rule);
      }
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  String exportReplaceRules({List<int>? ruleIds}) {
    final rulesToExport = ruleIds != null
        ? _replaceRules.where((r) => ruleIds.contains(r.id)).toList()
        : _replaceRules;

    return jsonEncode(rulesToExport.map((r) => r.toJson()).toList());
  }

  String exportSelectedRules() {
    return exportReplaceRules(ruleIds: _selectedRules.toList());
  }

  Future<void> importFromJson(String jsonString) async {
    try {
      final List<dynamic> jsonList = jsonDecode(jsonString);
      final rules = jsonList
          .map((json) => ReplaceRule.fromJson(json as Map<String, dynamic>))
          .toList();
      await importReplaceRules(rules);
    } catch (e) {
      throw Exception('导入失败: ${e.toString()}');
    }
  }

  // Test replace rule
  String testReplaceRule(ReplaceRule rule, String testText) {
    try {
      if (rule.isRegex) {
        final regex = RegExp(rule.pattern, multiLine: true);
        return testText.replaceAll(regex, rule.replacement);
      } else {
        return testText.replaceAll(rule.pattern, rule.replacement);
      }
    } catch (e) {
      throw Exception('测试失败: ${e.toString()}');
    }
  }

  // Utility methods
  ReplaceRule? getReplaceRule(int ruleId) {
    try {
      return _replaceRules.firstWhere((r) => r.id == ruleId);
    } catch (e) {
      return null;
    }
  }

  Future<void> refresh() async {
    await initialize();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  // Sorting
  Future<void> updateRuleOrder(int ruleId, int newOrder) async {
    try {
      final rule = _replaceRules.firstWhere((r) => r.id == ruleId);
      final updatedRule = rule.copyWith(order: newOrder);
      await _databaseService.updateReplaceRule(updatedRule.toJson());
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // Top/bottom operations
  Future<void> moveRuleToTop(int ruleId) async {
    if (_replaceRules.isEmpty) return;

    final minOrder = _replaceRules
        .map((r) => r.order)
        .reduce((a, b) => a < b ? a : b);
    await updateRuleOrder(ruleId, minOrder - 1);
  }

  Future<void> moveRuleToBottom(int ruleId) async {
    if (_replaceRules.isEmpty) return;

    final maxOrder = _replaceRules
        .map((r) => r.order)
        .reduce((a, b) => a > b ? a : b);
    await updateRuleOrder(ruleId, maxOrder + 1);
  }

  // Reorder rules
  Future<void> reorderRules(int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;

    final rule = _filteredRules[oldIndex];
    final targetRule = _filteredRules[newIndex];

    // Update the sort order to place the rule at the new position
    await updateRuleOrder(rule.id, targetRule.sortOrder);

    // Adjust other rules' sort orders if needed
    final direction = newIndex > oldIndex ? 1 : -1;
    final start = newIndex > oldIndex ? oldIndex + 1 : newIndex;
    final end = newIndex > oldIndex ? newIndex : oldIndex - 1;

    for (int i = start; i <= end; i++) {
      final ruleToAdjust = _filteredRules[i];
      await updateRuleOrder(
        ruleToAdjust.id,
        ruleToAdjust.sortOrder - direction,
      );
    }
  }

  // Create rule groups
  Future<void> createRuleGroup(String groupName, List<int> ruleIds) async {
    try {
      for (final ruleId in ruleIds) {
        final rule = _replaceRules.firstWhere((r) => r.id == ruleId);
        final updatedRule = rule.copyWith(group: groupName);
        await _databaseService.updateReplaceRule(updatedRule.toJson());
      }
      await _loadReplaceRules();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }
}
