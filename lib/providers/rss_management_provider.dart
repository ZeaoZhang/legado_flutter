import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/models/rss_source_preview_item.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/import/generic_import_service.dart';
import 'package:legado_ios/services/import/rss_import_preview_service.dart';
import 'package:legado_ios/utils/rss_source_rule_validator.dart';
import 'dart:convert';
import 'package:uuid/uuid.dart';

enum RssSourceUpdateOutcome {
  updated,
  updatedWithVariableCleanupPending,
}

class RSSManagementProvider extends ChangeNotifier {
  final DatabaseService _databaseService;
  final GenericImportService? _importService;
  final RssImportPreviewService? _feedPreviewService;
  final RssRepository _rssRepository;
  RssRefreshManager? _refreshManager;
  bool _isDisposed = false;

  RSSManagementProvider({
    required DatabaseService databaseService,
    GenericImportService? importService,
    RssImportPreviewService? feedPreviewService,
    RssRepository? rssRepository,
    RssRefreshManager? refreshManager,
  }) : _databaseService = databaseService,
       _importService = importService,
       _feedPreviewService = feedPreviewService,
       _rssRepository =
           rssRepository ?? RssRepository(databaseService: databaseService),
       _refreshManager = refreshManager;

  // RSS sources list
  List<RssSource> _rssSources = [];
  List<RssSource> _filteredRssSources = [];

  // Selection state
  Set<String> _selectedSources = {};
  bool _isSelecting = false;

  // Search and filter
  String _searchQuery = '';
  String? _selectedGroup;
  bool _showEnabledOnly = false;

  // Loading states
  bool _isLoading = true;
  String? _error;
  String? _lastUpdateWarning;

  int? _allArticleCount;
  int? _unreadArticleCount;
  int? _starredArticleCount;
  bool _isRefreshingAll = false;
  String? _refreshAllMessage;
  final Set<String> _failedRefreshSources = {};

  bool sourceRefreshFailed(String sourceUrl) =>
      _failedRefreshSources.contains(sourceUrl);

  // Getters
  List<RssSource> get rssSources => List.unmodifiable(_filteredRssSources);
  Set<String> get selectedSources => Set.unmodifiable(_selectedSources);
  bool get isSelecting => _isSelecting;
  String get searchQuery => _searchQuery;
  String? get selectedGroup => _selectedGroup;
  bool get showEnabledOnly => _showEnabledOnly;
  bool get isLoading => _isLoading;
  String? get error => _error;
  String? get lastUpdateWarning => _lastUpdateWarning;
  int? get allArticleCount => _allArticleCount;
  int? get unreadArticleCount => _unreadArticleCount;
  int? get starredArticleCount => _starredArticleCount;
  bool get isRefreshingAll => _isRefreshingAll;
  String? get refreshAllMessage => _refreshAllMessage;
  List<RssSource> get enabledRssSources =>
      _rssSources.where((source) => source.enabled).toList(growable: false);

  // Statistics
  int get totalSources => _rssSources.length;
  int get enabledSources =>
      _rssSources.where((source) => source.enabled).length;
  int get selectedCount => _selectedSources.length;

  // Groups
  List<String> get availableGroups {
    final groups = <String>{};
    for (final source in _rssSources) {
      if (source.sourceGroup != null && source.sourceGroup!.isNotEmpty) {
        groups.addAll(source.groupList);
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

      await _loadRssSources();
      await _loadSmartEntryCounts();
      if (_isDisposed) return;

      _isLoading = false;
    } catch (e, stackTrace) {
      if (_isDisposed) return;
      _error = '无法载入订阅，请重试';
      _isLoading = false;
      AppLogger.instance.debug('[RSSManagementProvider] load failed: $e');
      AppLogger.instance.debug(stackTrace.toString());
    }
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (_isDisposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  Future<void> _loadRssSources() async {
    final sourceData = await _databaseService.getAllRssSources();
    _rssSources = sourceData.map((data) {
      // 归一化数据库中的数据，处理可能的 int -> bool 类型转换
      final normalized = RssSourceCompat.normalizeMapWithValues(data);
      return RssSource.fromJson(normalized);
    }).toList();
    _applyFilters();
  }

  Future<void> _loadSmartEntryCounts() async {
    try {
      final counts = await Future.wait<int>([
        _rssRepository.getAllArticleCount(),
        _rssRepository.getAllUnreadArticleCount(),
        _rssRepository.getAllStarredArticleCount(),
      ]);
      _allArticleCount = counts[0];
      _unreadArticleCount = counts[1];
      _starredArticleCount = counts[2];
    } catch (e, stackTrace) {
      _allArticleCount = null;
      _unreadArticleCount = null;
      _starredArticleCount = null;
      AppLogger.instance.debug(
        '[RSSManagementProvider] smart entry counts unavailable: $e',
      );
      AppLogger.instance.debug(stackTrace.toString());
    }
  }

  void _applyFilters() {
    var filtered = _rssSources.where((source) {
      // Search query filter
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final matchesName = source.sourceName.toLowerCase().contains(query);
        final matchesUrl = source.sourceUrl.toLowerCase().contains(query);
        final matchesGroup =
            source.sourceGroup?.toLowerCase().contains(query) ?? false;
        final matchesComment =
            source.sourceComment?.toLowerCase().contains(query) ?? false;

        if (!matchesName && !matchesUrl && !matchesGroup && !matchesComment) {
          return false;
        }
      }

      // Group filter
      if (_selectedGroup != null) {
        if (!source.groupList.contains(_selectedGroup)) {
          return false;
        }
      }

      // Enabled filter
      if (_showEnabledOnly && !source.enabled) {
        return false;
      }

      return true;
    }).toList();

    // Sort by custom order, then by name
    filtered.sort((a, b) {
      if (a.customOrder != b.customOrder) {
        return a.customOrder.compareTo(b.customOrder);
      }
      return a.sourceName.compareTo(b.sourceName);
    });

    _filteredRssSources = filtered;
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
      _selectedSources.clear();
    }
    notifyListeners();
  }

  void selectSource(String sourceUrl) {
    _selectedSources.add(sourceUrl);
    notifyListeners();
  }

  void deselectSource(String sourceUrl) {
    _selectedSources.remove(sourceUrl);
    notifyListeners();
  }

  void toggleSourceSelection(String sourceUrl) {
    if (_selectedSources.contains(sourceUrl)) {
      _selectedSources.remove(sourceUrl);
    } else {
      _selectedSources.add(sourceUrl);
    }
    notifyListeners();
  }

  void selectAll() {
    _selectedSources.addAll(_filteredRssSources.map((s) => s.sourceUrl));
    notifyListeners();
  }

  void selectNone() {
    _selectedSources.clear();
    notifyListeners();
  }

  void selectInverse() {
    final allUrls = _filteredRssSources.map((s) => s.sourceUrl).toSet();
    final newSelection = allUrls.difference(_selectedSources);
    _selectedSources = newSelection;
    notifyListeners();
  }

  Future<RssFeedPreview> previewStandardFeed(String input, CancelToken token) {
    return (_feedPreviewService ??
            RssImportPreviewService(databaseService: _databaseService))
        .previewStandardFeed(input, cancelToken: token);
  }

  Future<RssSource> subscribeToStandardFeed(RssFeedPreview preview) async {
    final source = await _rssRepository.insertStandardFeed(
      preview.source,
      preview.articles,
      requestedUrl: preview.requestedUrl,
    );
    if (!_isDisposed) {
      await _loadRssSources();
      await _loadSmartEntryCounts();
      if (!_isDisposed) notifyListeners();
    }
    return source;
  }

  // RSS source operations
  Future<void> addRssSource(RssSource source) async {
    try {
      await _databaseService.insertRssSource(source.toJson());
      _error = null;
      await _loadRssSources();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<RssSourceUpdateOutcome> updateRssSource(
    RssSource original,
    RssSource source,
  ) async {
    _lastUpdateWarning = null;
    final before = original.toJson();
    final changes = source.toJson()
      ..removeWhere((key, value) => before[key] == value);
    if (changes.isEmpty) return RssSourceUpdateOutcome.updated;
    final urlChanged = original.sourceUrl != source.sourceUrl;
    var migration = RssVariableMigration.none;
    final migrationToken = urlChanged ? const Uuid().v4() : null;
    if (urlChanged) {
      // Prepare variables before updating the database so conflicts or write
      // failures abort the URL change without leaving a broken binding.
      migration = await RssTemplateEngine.instance.prepareVariableMigration(
        original.sourceUrl,
        source.sourceUrl,
        databaseToken: migrationToken,
      );
      if (migration == RssVariableMigration.conflict) {
        const message = '新地址已设置不同的模板变量，已保留双方且订阅地址未修改。请先清除新地址变量或更换地址。';
        _error = message;
        notifyListeners();
        throw const RssVariableMigrationException(message);
      }
      if (migration == RssVariableMigration.failed) {
        const message = '模板变量保存失败，订阅地址未修改，请重试。';
        _error = message;
        notifyListeners();
        throw const RssVariableMigrationException(message);
      }
    }
    try {
      await _databaseService.updateRssSource(
        original.sourceUrl,
        changes,
        variableMigrationToken: migration == RssVariableMigration.migrated
            ? migrationToken
            : null,
      );
    } catch (e) {
      var variableRollbackClean = true;
      if (urlChanged && migration == RssVariableMigration.migrated) {
        variableRollbackClean = await RssTemplateEngine.instance
            .abortVariableMigration(original.sourceUrl, source.sourceUrl,
                databaseToken: migrationToken);
      }
      _error = e.toString();
      notifyListeners();
      if (!variableRollbackClean) {
        const prefix =
            '订阅地址未修改，但目标地址的模板变量回滚未完成；已停用目标地址读取该变量，将在重启或重试时清理。';
        throw RssVariableMigrationException('$prefix原始错误：$e');
      }
      rethrow;
    }
    var outcome = RssSourceUpdateOutcome.updated;
    if (urlChanged) {
      if (migration == RssVariableMigration.migrated) {
        final completion = await RssTemplateEngine.instance
            .completeVariableMigration(original.sourceUrl, source.sourceUrl,
                databaseToken: migrationToken);
        if (completion == RssVariableMigration.migratedWithCleanupPending) {
          _lastUpdateWarning =
              '订阅地址已更新，但旧地址模板变量未能完全清理；旧地址变量已停用，将在重启或重试时继续清理。';
          outcome = RssSourceUpdateOutcome.updatedWithVariableCleanupPending;
        }
      }
      if (_selectedSources.remove(original.sourceUrl)) {
        _selectedSources.add(source.sourceUrl);
      }
      _failedRefreshSources.remove(original.sourceUrl);
    }
    _error = null;
    await _loadRssSources();
    notifyListeners();
    return outcome;
  }

  Future<void> deleteRssSource(String sourceUrl) async {
    try {
      await _databaseService.deleteRssSource(sourceUrl);
      await _loadRssSources();
      _selectedSources.remove(sourceUrl);
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> deleteSelectedSources() async {
    try {
      for (final sourceUrl in _selectedSources) {
        await _databaseService.deleteRssSource(sourceUrl);
      }
      await _loadRssSources();
      _selectedSources.clear();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> enableSource(String sourceUrl, bool enabled) async {
    try {
      final source = _rssSources.firstWhere((s) => s.sourceUrl == sourceUrl);
      await _databaseService.updateRssSource(source.sourceUrl, {'enabled': enabled ? 1 : 0});
      await _loadRssSources();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> enableSelectedSources(bool enabled) async {
    try {
      for (final sourceUrl in _selectedSources) {
        await enableSource(sourceUrl, enabled);
      }
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // Group operations
  Future<void> addGroupToSelected(String group) async {
    try {
      for (final sourceUrl in _selectedSources) {
        final source = _rssSources.firstWhere((s) => s.sourceUrl == sourceUrl);
        final updatedSource = source.addGroup(group);
        await _databaseService.updateRssSource(sourceUrl, {'source_group': updatedSource.sourceGroup});
      }
      await _loadRssSources();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> removeGroupFromSelected(String group) async {
    try {
      for (final sourceUrl in _selectedSources) {
        final source = _rssSources.firstWhere((s) => s.sourceUrl == sourceUrl);
        final updatedSource = source.removeGroup(group);
        await _databaseService.updateRssSource(sourceUrl, {'source_group': updatedSource.sourceGroup});
      }
      await _loadRssSources();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // Import/Export
  Future<void> importRssSources(List<RssSource> sources) async {
    try {
      // 批量插入提高性能
      final sourceMaps = sources.map((s) => s.toJson()).toList();
      await _databaseService.insertRssSources(sourceMaps);
      await _loadRssSources();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  String exportRssSources({List<String>? sourceUrls}) {
    final sourcesToExport = sourceUrls != null
        ? _rssSources.where((s) => sourceUrls.contains(s.sourceUrl)).toList()
        : _rssSources;

    return jsonEncode(sourcesToExport.map((s) => s.toJson()).toList());
  }

  String exportSelectedSources() {
    return exportRssSources(sourceUrls: _selectedSources.toList());
  }

  /// 从 JSON 导入 RSS 订阅源
  ///
  /// 支持以下三种格式:
  /// 1. 单个订阅源对象: {sourceUrl: "...", ...}
  /// 2. 订阅源数组: [{...}, {...}]
  /// 3. 同步封包: {rss_sources: [...], ...}
  ///
  /// 字段命名支持驼峰(Android/标准)和下划线(iOS内部)两种风格，
  /// bool 字段支持 0/1/"true"/"false" 等多种表示。
  ///
  /// 校验失败的源不会被导入，返回结果包含失败信息。
  Future<RssImportResult> importFromJson(String jsonString) async {
    try {
      final payload = jsonDecode(jsonString);

      // 使用统一的归一化入口处理所有格式和类型转换
      final normalizedMaps = RssSourceCompat.prepareSources(payload);

      if (normalizedMaps.isEmpty) {
        throw Exception('没有要导入的 RSS 源');
      }

      // 解析并校验
      final sources = <RssSource>[];
      final validationErrors = <String>[];

      for (int i = 0; i < normalizedMaps.length; i++) {
        try {
          final source = RssSource.fromJson(normalizedMaps[i]);

          // 校验规则
          final result = RssSourceRuleValidator.validate(source);
          if (!result.isValid) {
            final name = source.sourceName.isNotEmpty
                ? source.sourceName
                : source.sourceUrl;
            validationErrors.add('$name: ${result.errors.join('；')}');
            continue;
          }

          sources.add(source);
        } catch (e) {
          validationErrors.add('第 ${i + 1} 项解析失败: $e');
        }
      }

      if (sources.isEmpty) {
        final message = validationErrors.isNotEmpty
            ? 'RSS源规则校验失败，未导入任何源'
            : '没有有效的 RSS 源';
        return RssImportResult(
          success: false,
          message: message,
          totalCount: normalizedMaps.length,
          successCount: 0,
          errors: validationErrors,
        );
      }

      await importRssSources(sources);

      final message = validationErrors.isEmpty
          ? '成功导入 ${sources.length} 个 RSS 源'
          : '成功导入 ${sources.length} 个 RSS 源，${validationErrors.length} 个失败';

      return RssImportResult(
        success: true,
        message: message,
        totalCount: normalizedMaps.length,
        successCount: sources.length,
        errors: validationErrors,
      );
    } on ArgumentError catch (e) {
      throw Exception('导入失败: ${e.message}');
    } catch (e) {
      if (e is Exception) rethrow;
      throw Exception('导入失败: ${e.toString()}');
    }
  }

  /// 从 URL 导入 RSS 订阅源
  ///
  /// 从网络 URL 下载 JSON 数据并导入 RSS 订阅源。
  /// 内部调用 [GenericImportService] 下载 JSON，然后复用 [importFromJson] 进行解析和导入。
  ///
  /// [url] 数据源 URL，必须以 http:// 或 https:// 开头
  /// [service] 可选的导入服务实例，用于测试时注入 mock
  ///
  /// 异常处理：
  /// - URL 校验失败：抛出 Exception('请输入以 http/https 开头的链接')
  /// - 下载失败：抛出网络异常，包含 HTTP 状态码或连接错误
  /// - JSON 解析失败：抛出解析异常
  /// - 数据库写入失败：抛出数据库异常
  Future<void> importFromUrl(
    String url, {
    GenericImportService? service,
  }) async {
    // URL 校验
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw Exception('请输入以 http:// 或 https:// 开头的链接');
    }

    try {
      // 使用提供的 service 或默认实例
      final importService = service ?? _importService ?? GenericImportService();

      // 下载 JSON 数据
      final data = await importService.downloadJson(url);

      // 将下载的数据转换为 JSON 字符串
      final jsonString = jsonEncode(data);

      // 复用 importFromJson 进行解析和导入
      await importFromJson(jsonString);
    } on Exception {
      // 已经是 Exception，直接重新抛出
      rethrow;
    } catch (e) {
      // 其他错误，包装为 Exception
      throw Exception('从 URL 导入失败: ${e.toString()}');
    }
  }

  // Utility methods
  RssSource? getRssSource(String sourceUrl) {
    try {
      return _rssSources.firstWhere((s) => s.sourceUrl == sourceUrl);
    } catch (e) {
      return null;
    }
  }

  Future<void> refresh() async {
    await initialize();
  }

  Future<void> refreshAllEnabledSources({bool force = true}) =>
      _refreshSources(enabledRssSources, force: force);

  Future<void> retrySourceRefresh(RssSource source) =>
      _refreshSources([source], force: true);

  Future<void> _refreshSources(
    List<RssSource> sources, {
    required bool force,
  }) async {
    if (_isRefreshingAll || sources.isEmpty) return;
    _isRefreshingAll = true;
    _refreshAllMessage = null;
    notifyListeners();

    var successCount = 0;
    var failCount = 0;
    var partialCount = 0;
    var changedCount = 0;
    try {
      for (final source in sources) {
        if (_isDisposed) return;
        final url = source.sourceUrl;
        try {
          final task = await (_refreshManager ??= RssRefreshManager()).enqueue(
            url,
            force: force,
          );
          final result = await task.future;
          changedCount += result.inserted + result.updated;
          if (result.hasPartialFailure) {
            _failedRefreshSources.add(url);
            partialCount++;
          } else {
            _failedRefreshSources.remove(url);
            successCount++;
          }
        } catch (_) {
          _failedRefreshSources.add(url);
          failCount++;
        }
      }
      await _loadRssSources();
      await _loadSmartEntryCounts();
      _error = null;
      _refreshAllMessage = partialCount > 0
          ? '刷新完成：成功 $successCount，部分失败 $partialCount，失败 $failCount'
          : failCount > 0
          ? '刷新完成：成功 $successCount，失败 $failCount'
          : changedCount == 0
          ? '暂无更新'
          : '已刷新 $successCount 个订阅源';
    } catch (e, stackTrace) {
      _refreshAllMessage = '无法更新订阅列表，请重试';
      AppLogger.instance.debug('[RSSManagementProvider] refresh failed: $e');
      AppLogger.instance.debug(stackTrace.toString());
    } finally {
      _isRefreshingAll = false;
      notifyListeners();
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  // Sorting
  Future<void> updateSourceOrder(String sourceUrl, int newOrder) async {
    try {
      final source = _rssSources.firstWhere((s) => s.sourceUrl == sourceUrl);
      await _databaseService.updateRssSource(source.sourceUrl, {'custom_order': newOrder});
      await _loadRssSources();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  // Top/bottom operations
  Future<void> moveSourceToTop(String sourceUrl) async {
    if (_rssSources.isEmpty) return;

    final minOrder = _rssSources
        .map((s) => s.customOrder)
        .reduce((a, b) => a < b ? a : b);
    await updateSourceOrder(sourceUrl, minOrder - 1);
  }

  Future<void> moveSourceToBottom(String sourceUrl) async {
    if (_rssSources.isEmpty) return;

    final maxOrder = _rssSources
        .map((s) => s.customOrder)
        .reduce((a, b) => a > b ? a : b);
    await updateSourceOrder(sourceUrl, maxOrder + 1);
  }

  // ==========================================================================
  // 预览导入功能
  // ==========================================================================

  /// 从 JSON 字符串或 URL 解析并生成预览列表
  ///
  /// 支持以下格式：
  /// 1. JSON 字符串（单个对象、数组或同步封包）
  /// 2. HTTP/HTTPS URL
  /// 3. 聚合配置 { "sourceUrls": ["url1", "url2"] }
  ///
  /// 返回预览项列表，包含已存在标记和默认保留策略
  Future<List<RssSourcePreviewItem>> importWithPreview(String input) async {
    try {
      final previewService = RssImportPreviewService(
        databaseService: _databaseService,
      );

      return await previewService.parseAndPreview(input);
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  /// 确认导入选中的预览项
  ///
  /// 根据每个预览项的选中状态和保留策略执行导入：
  /// - 仅导入 selected = true 的项
  /// - 校验失败的项不会被导入
  /// - 已存在的源根据 preserveFields 决定哪些字段保留原值
  /// - 新源直接插入
  ///
  /// 返回导入结果，包含成功数量和失败信息
  Future<RssImportResult> confirmImport(
    List<RssSourcePreviewItem> previewItems,
  ) async {
    try {
      int importedCount = 0;
      final errors = <String>[];

      for (final item in previewItems) {
        if (!item.selected) {
          continue; // 跳过未勾选的项
        }

        // 校验规则
        if (!item.isValid) {
          final name = item.source.sourceName.isNotEmpty
              ? item.source.sourceName
              : item.source.sourceUrl;
          errors.add('$name: ${item.validationErrors.join('；')}');
          continue;
        }

        // 应用保留策略生成最终要保存的订阅源
        final finalSource = item.applyPreservePolicy();

        // 插入或更新数据库
        await _databaseService.insertRssSource(finalSource.toJson(), replaceExisting: true);
        importedCount++;
      }

      // 刷新列表
      await _loadRssSources();
      notifyListeners();

      final selectedCount = previewItems.where((item) => item.selected).length;
      final message = errors.isEmpty
          ? '成功导入 $importedCount 个 RSS 源'
          : '成功导入 $importedCount 个 RSS 源，${errors.length} 个失败';

      return RssImportResult(
        success: importedCount > 0,
        message: message,
        totalCount: selectedCount,
        successCount: importedCount,
        errors: errors,
      );
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  /// 批量设置预览项的选中状态
  ///
  /// 用于全选/全不选操作
  List<RssSourcePreviewItem> setAllSelected(
    List<RssSourcePreviewItem> items,
    bool selected,
  ) {
    return items.map((item) => item.copyWith(selected: selected)).toList();
  }

  /// 反选预览项
  List<RssSourcePreviewItem> invertSelection(List<RssSourcePreviewItem> items) {
    return items.map((item) => item.toggleSelected()).toList();
  }

  /// 仅选择新源
  List<RssSourcePreviewItem> selectNewOnly(List<RssSourcePreviewItem> items) {
    return items.map((item) => item.copyWith(selected: !item.exists)).toList();
  }

  /// 仅选择已存在的源
  List<RssSourcePreviewItem> selectExistingOnly(
    List<RssSourcePreviewItem> items,
  ) {
    return items.map((item) => item.copyWith(selected: item.exists)).toList();
  }
}

/// RSS 导入结果
class RssImportResult {
  final bool success;
  final String message;
  final int totalCount;
  final int successCount;
  final List<String> errors;

  RssImportResult({
    required this.success,
    required this.message,
    this.totalCount = 0,
    this.successCount = 0,
    this.errors = const [],
  });

  int get failedCount => totalCount - successCount;
}
