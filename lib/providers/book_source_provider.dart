import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/book_source_groups.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/database/database_service.dart';

class BookSourceProvider extends ChangeNotifier {
  final DatabaseService _databaseService;
  final BookSourceImportExportService _importExportService;
  late final BookSourceChangeNotifier _changeNotifier;

  int _lastSeenRevision = -1;
  bool _reloadQueued = false;
  bool _disposed = false;

  BookSourceProvider()
    : _databaseService = DatabaseService(),
      _importExportService = BookSourceImportExportService(
        databaseService: DatabaseService(),
      ) {
    _initChangeListener();
  }

  @visibleForTesting
  BookSourceProvider.forTest(this._databaseService, this._importExportService);

  List<BookSource> _sources = [];
  List<String>? _groupNames;
  bool _isLoading = false;
  String? _error;

  List<BookSource> get sources => _sources;
  bool get isLoading => _isLoading;
  String? get error => _error;

  void _initChangeListener() {
    _changeNotifier = BookSourceChangeNotifier.instance;
    _lastSeenRevision = _changeNotifier.revision;
    _changeNotifier.addListener(_onBookSourceChanged);
  }

  void _onBookSourceChanged() {
    if (_disposed) return;

    final revision = _changeNotifier.revision;
    if (revision == _lastSeenRevision) return;
    _lastSeenRevision = revision;

    // 避免在加载过程中并发触发多次查询
    if (_isLoading) {
      _reloadQueued = true;
      return;
    }

    unawaited(loadSources());
  }

  /// 加载所有书源
  Future<void> loadSources() async {
    _setLoading(true);
    try {
      _sources = await _databaseService.getAllBookSources();
      _groupNames = null;
      _error = null;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('加载书源失败: $e');
    } finally {
      _setLoading(false);
      if (_reloadQueued && !_disposed) {
        _reloadQueued = false;
        unawaited(loadSources());
      }
    }
  }

  /// 添加书源
  Future<void> addSource(BookSource source) async {
    try {
      await _databaseService.insertBookSource(source);
      _sources.add(source);
      _groupNames = null;
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('添加书源失败: $e');
      notifyListeners();
    }
  }

  /// 批量添加书源
  Future<void> addSources(List<BookSource> sources) async {
    try {
      for (final source in sources) {
        await _databaseService.insertBookSource(source);
        _sources.add(source);
        _groupNames = null;
      }
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('批量添加书源失败: $e');
      notifyListeners();
    }
  }

  /// 删除书源
  Future<void> removeSource(String sourceUrl) async {
    try {
      await _databaseService.deleteBookSource(sourceUrl);
      _sources.removeWhere((source) => source.bookSourceUrl == sourceUrl);
      _groupNames = null;
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('删除书源失败: $e');
      notifyListeners();
    }
  }

  /// 更新书源
  Future<void> updateSource(BookSource source) async {
    try {
      await _databaseService.updateBookSource(source);
      final index = _sources.indexWhere(
        (s) => s.bookSourceUrl == source.bookSourceUrl,
      );
      if (index != -1) {
        if (_sources[index].bookSourceGroup != source.bookSourceGroup) {
          _groupNames = null;
        }
        _sources[index] = source;
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('更新书源失败: $e');
      notifyListeners();
    }
  }

  /// 启用/禁用书源
  Future<void> toggleSourceEnabled(String sourceUrl) async {
    try {
      final source = _sources.firstWhere((s) => s.bookSourceUrl == sourceUrl);
      final updatedSource = BookSource(
        bookSourceUrl: source.bookSourceUrl,
        bookSourceName: source.bookSourceName,
        bookSourceGroup: source.bookSourceGroup,
        bookSourceType: source.bookSourceType,
        enabled: !source.enabled,
        weight: source.weight,
        bookSourceComment: source.bookSourceComment,
        lastUpdateTime: source.lastUpdateTime,
        variableComment: source.variableComment,
        header: source.header,
        loginUrl: source.loginUrl,
        loginUi: source.loginUi,
        loginCheckJs: source.loginCheckJs,
        coverDecodeJs: source.coverDecodeJs,
        searchUrl: source.searchUrl,
        exploreUrl: source.exploreUrl,
        ruleSearch: source.ruleSearch,
        ruleExplore: source.ruleExplore,
        ruleBookInfo: source.ruleBookInfo,
        ruleToc: source.ruleToc,
        ruleContent: source.ruleContent,
      );
      await updateSource(updatedSource);
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('切换书源状态失败: $e');
      notifyListeners();
    }
  }

  /// 排序书源
  void sortSources(String sortType) {
    _groupNames = null; // First spelling wins when names differ only in case.
    switch (sortType) {
      case 'name':
        _sources.sort((a, b) => a.bookSourceName.compareTo(b.bookSourceName));
        break;
      case 'weight':
        _sources.sort((a, b) => b.weight.compareTo(a.weight));
        break;
      case 'updateTime':
        _sources.sort((a, b) => b.lastUpdateTime.compareTo(a.lastUpdateTime));
        break;
      case 'group':
        _sources.sort((a, b) {
          final groupA = a.bookSourceGroup ?? '';
          final groupB = b.bookSourceGroup ?? '';
          return groupA.compareTo(groupB);
        });
        break;
      case 'enabled':
        _sources.sort((a, b) {
          if (a.enabled && !b.enabled) return -1;
          if (!a.enabled && b.enabled) return 1;
          return 0;
        });
        break;
    }
    notifyListeners();
  }

  /// 从URL导入书源
  Future<void> importFromUrl(String url) async {
    try {
      _setLoading(true);
      // For now, we'll use a placeholder that shows the URL would be downloaded
      // In a real implementation, you'd need to add importFromUrl method to the service
      _error = '从URL导入功能需要在服务中实现: $url';
      AppLogger.instance.debug('从URL导入书源功能需要实现: $url');
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('从URL导入书源失败: $e');
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  /// 从文件导入书源
  Future<void> importFromFile() async {
    try {
      _setLoading(true);
      final result = await _importExportService.importFromFile();
      if (result.success) {
        // The service doesn't return the actual sources in the current implementation
        // This would need to be updated when the service is fully implemented
        AppLogger.instance.debug('导入成功: ${result.message}');
      } else {
        _error = result.message;
        AppLogger.instance.debug('从文件导入书源失败: ${result.message}');
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('从文件导入书源失败: $e');
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  /// 导出书源
  Future<void> exportSources(String format, {List<BookSource>? sources}) async {
    try {
      ExportFormat exportFormat;
      switch (format.toLowerCase()) {
        case 'json':
          exportFormat = ExportFormat.json;
          break;
        case 'legadojson':
          exportFormat = ExportFormat.legadoJson;
          break;
        case 'txt':
          exportFormat = ExportFormat.txt;
          break;
        default:
          exportFormat = ExportFormat.json;
      }

      final sourcesToExport = sources ?? _sources;
      final result = await _importExportService.exportToFile(
        sourcesToExport,
        format: exportFormat,
      );
      if (!result.success) {
        _error = result.message;
        AppLogger.instance.debug('导出书源失败: ${result.message}');
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('导出书源失败: $e');
      notifyListeners();
    }
  }

  /// 分享书源
  Future<void> shareSources(List<BookSource>? sources) async {
    try {
      final sourcesToShare = sources ?? _sources;
      AppLogger.instance.debug('分享功能需要实现，书源数量: ${sourcesToShare.length}');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('分享书源失败: $e');
      notifyListeners();
    }
  }

  /// 复制书源链接
  Future<void> copySourceUrl(String sourceUrl) async {
    try {
      AppLogger.instance.debug('复制链接功能需要实现: $sourceUrl');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('复制链接失败: $e');
      notifyListeners();
    }
  }

  /// 测试书源
  Future<ValidationResult> testSource(
    String sourceUrl, {
    ValidationConfig? config,
    CancelToken? cancelToken,
  }) async {
    final source = sources
        .where((s) => s.bookSourceUrl == sourceUrl)
        .firstOrNull;
    if (source == null) {
      return ValidationResult(
        sourceUrl: sourceUrl,
        outcome: ValidationOutcome.inconclusive,
        status: '未确定：书源已移除',
        responseTime: 0,
      );
    }
    if (config != null &&
        config.testTypes.length == 1 &&
        config.testTypes.single == ValidationType.search &&
        source.searchUrl?.trim().isNotEmpty != true) {
      return ValidationResult(
        sourceUrl: sourceUrl,
        outcome: ValidationOutcome.inconclusive,
        status: '未配置搜索地址',
        responseTime: 0,
      );
    }
    return BookSourceValidationService.instance.validateSource(
      source,
      config: config,
      cancelToken: cancelToken,
    );
  }

  /// 检查书源更新
  Future<void> checkSourceUpdates() async {
    try {
      _setLoading(true);
      AppLogger.instance.debug('检查书源更新功能需要实现，当前书源数量: ${_sources.length}');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('检查书源更新失败: $e');
      notifyListeners();
    } finally {
      _setLoading(false);
    }
  }

  /// 获取启用的书源
  List<BookSource> getEnabledSources() {
    return _sources.where((source) => source.enabled).toList();
  }

  /// 按分组获取书源
  List<BookSource> getSourcesByGroup(String? group) {
    if (group == null || group.trim().isEmpty) {
      return sources
          .where((source) => sourceGroupNames(source.bookSourceGroup).isEmpty)
          .toList();
    }
    return searchSources('', group: group);
  }

  /// 搜索书源
  List<BookSource> searchSources(String query, {String? group, bool? enabled}) {
    final keyword = query.trim().toLowerCase();
    if (keyword.isEmpty && group == null && enabled == null) return sources;

    return sources.where((source) {
      if (group != null &&
          !belongsToSourceGroup(source.bookSourceGroup, group)) {
        return false;
      }
      if (enabled != null && source.enabled != enabled) return false;
      return keyword.isEmpty ||
          source.bookSourceName.toLowerCase().contains(keyword) ||
          source.bookSourceUrl.toLowerCase().contains(keyword) ||
          (source.bookSourceComment?.toLowerCase().contains(keyword) ?? false);
    }).toList();
  }

  /// 获取所有分组
  List<String> getAllGroups() {
    final cached = _groupNames;
    if (cached != null) return cached;
    final names = <String, String>{};
    for (final source in sources) {
      for (final name in sourceGroupNames(source.bookSourceGroup)) {
        names.putIfAbsent(sourceGroupKey(name), () => name);
      }
    }
    return _groupNames = List.unmodifiable(names.values.toList()..sort());
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// 启用所有书源
  Future<void> enableAllSources() async {
    try {
      for (final source in _sources) {
        if (!source.enabled) {
          await toggleSourceEnabled(source.bookSourceUrl);
        }
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('启用所有书源失败: $e');
      notifyListeners();
    }
  }

  /// 禁用所有书源
  Future<void> disableAllSources() async {
    try {
      for (final source in _sources) {
        if (source.enabled) {
          await toggleSourceEnabled(source.bookSourceUrl);
        }
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('禁用所有书源失败: $e');
      notifyListeners();
    }
  }

  /// 删除所有书源
  Future<void> deleteAllSources() async {
    try {
      final sourceUrls = _sources
          .map((source) => source.bookSourceUrl)
          .toList(growable: false);
      for (final sourceUrl in sourceUrls) {
        await removeSource(sourceUrl);
      }
      _sources.clear();
      _groupNames = null;
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('删除所有书源失败: $e');
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_lastSeenRevision != -1) {
      _changeNotifier.removeListener(_onBookSourceChanged);
    }
    super.dispose();
  }
}
