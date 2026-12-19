import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';

/// Import progress tracker
class ImportProgress {
  final int current;
  final int total;

  ImportProgress(this.current, this.total);

  double get percentage => total > 0 ? current / total : 0;
}

/// Import history record
class ImportHistoryRecord {
  final ImportSourceType sourceType;
  final String? url;
  final int timestamp;
  final bool success;
  final int totalCount;
  final int successCount;
  final int failedCount;
  final List<String> errors;
  final List<String> warnings;

  ImportHistoryRecord({
    required this.sourceType,
    this.url,
    required this.timestamp,
    required this.success,
    required this.totalCount,
    required this.successCount,
    required this.failedCount,
    required this.errors,
    this.warnings = const [],
  });
}

/// Book source import/export provider
class BookSourceImportExportProvider extends ChangeNotifier {
  final BookSourceImportExportService _service;

  BookSourceImportExportProvider({BookSourceImportExportService? service})
    : _service =
          service ??
          BookSourceImportExportService(databaseService: DatabaseService());

  bool _isLoading = false;
  String? _progressMessage;
  ImportProgress? _importProgress;
  ImportExportResult? _lastResult;
  final List<ImportHistoryRecord> _importHistory = [];

  // Conflict resolution options
  ConflictResolution _conflictResolution = ConflictResolution.ask;

  // 预览相关状态
  ImportPreviewResult? _previewResult;
  bool _isInPreviewMode = false;
  ImportSourceType? _previewSourceType;
  String? _previewSourceUrl;
  int _previewRequest = 0;

  bool get isLoading => _isLoading;
  String? get progressMessage => _progressMessage;
  ImportProgress? get importProgress => _importProgress;
  ImportExportResult? get lastResult => _lastResult;
  List<ImportHistoryRecord> get importHistory =>
      List.unmodifiable(_importHistory);
  ConflictResolution get conflictResolution => _conflictResolution;

  // 预览相关 getters
  ImportPreviewResult? get previewResult => _previewResult;
  bool get isInPreviewMode => _isInPreviewMode;
  bool get hasPreview =>
      _previewResult != null && _previewResult!.items.isNotEmpty;

  /// Initialize the provider
  Future<void> initialize() async {
    await _service.initialize();
  }

  /// Set conflict resolution strategy
  void setConflictResolution(ConflictResolution resolution) {
    _conflictResolution = resolution;
    notifyListeners();
  }

  /// Import from URL
  Future<void> importFromUrl(String url) async {
    _setLoading(true, '正在从URL下载...');
    try {
      // Determine overwrite setting based on conflict resolution
      final overwrite = _conflictResolution == ConflictResolution.replace;

      final result = await _service.importFromUrl(
        url,
        config: ImportExportConfig(
          overwriteExisting: overwrite,
          validateSources: true,
          enableDebugLog: true,
        ),
        onProgress: (message) {
          _setProgressMessage(message);
        },
      );

      await _processSources(result);
      _addToHistory(ImportSourceType.url, result, url: url);
    } catch (e) {
      _lastResult = ImportExportResult(success: false, message: '从URL导入失败: $e');
      AppLogger.instance.debug(
        '[ImportExportProvider] Import from URL error: $e',
      );
    } finally {
      _setLoading(false);
    }
  }

  /// Import from file
  Future<void> importFromFile(String? filePath) async {
    _setLoading(true, '正在读取文件...');
    try {
      // Determine overwrite setting based on conflict resolution
      final overwrite = _conflictResolution == ConflictResolution.replace;

      final result = await _service.importFromFile(
        filePath: filePath,
        config: ImportExportConfig(
          overwriteExisting: overwrite,
          validateSources: true,
          enableDebugLog: true,
        ),
        onProgress: (message) {
          _setProgressMessage(message);
        },
      );

      await _processSources(result);
      _addToHistory(ImportSourceType.file, result);
    } catch (e) {
      _lastResult = ImportExportResult(success: false, message: '从文件导入失败: $e');
      AppLogger.instance.debug(
        '[ImportExportProvider] Import from file error: $e',
      );
    } finally {
      _setLoading(false);
    }
  }

  /// Import from text/clipboard
  Future<void> importFromText(String text) async {
    _setLoading(true, '正在解析文本...');
    try {
      // Determine overwrite setting based on conflict resolution
      final overwrite = _conflictResolution == ConflictResolution.replace;

      final result = await _service.importFromContent(
        text,
        ImportExportConfig(
          overwriteExisting: overwrite,
          validateSources: true,
          enableDebugLog: true,
        ),
        (message) {
          _setProgressMessage(message);
        },
      );

      await _processSources(result);
      _addToHistory(ImportSourceType.clipboard, result);
    } catch (e) {
      _lastResult = ImportExportResult(success: false, message: '从文本导入失败: $e');
      AppLogger.instance.debug(
        '[ImportExportProvider] Import from text error: $e',
      );
    } finally {
      _setLoading(false);
    }
  }

  /// Import from QR code
  Future<void> importFromQRCode(String qrData) async {
    _setLoading(true, '正在解析二维码...');
    try {
      final result = await _service.importFromContent(
        qrData,
        const ImportExportConfig(),
        (message) {
          _setProgressMessage(message);
        },
      );

      await _processSources(result);
      _addToHistory(ImportSourceType.qrcode, result);
    } catch (e) {
      _lastResult = ImportExportResult(success: false, message: '从二维码导入失败: $e');
      AppLogger.instance.debug(
        '[ImportExportProvider] Import from QR code error: $e',
      );
    } finally {
      _setLoading(false);
    }
  }

  /// Save sources and return this operation's outcome without changing the import result.
  Future<ImportExportResult> exportToFile(
    List<BookSource> sources,
    ExportFormat format,
  ) async {
    _setLoading(true, '正在导出书源...');
    try {
      return await _service.exportToFile(
        sources,
        format: format,
        onProgress: (message) {
          _setProgressMessage(message);
        },
      );
    } catch (e) {
      final result = ImportExportResult(success: false, message: '导出失败: $e');
      AppLogger.instance.debug('[ImportExportProvider] Export error: $e');
      return result;
    } finally {
      _setLoading(false);
    }
  }

  /// Generate export content (for sharing or clipboard)
  Future<String> generateExportContent(
    List<BookSource> sources,
    ExportFormat format,
  ) async {
    switch (format) {
      case ExportFormat.json:
        return _service.formatAsJson(sources, false);
      case ExportFormat.legadoJson:
        return _service.formatAsJson(sources, true);
      case ExportFormat.txt:
        return _service.formatAsTxt(sources);
    }
  }

  /// Process imported sources
  Future<void> _processSources(ImportExportResult result) async {
    _lastResult = result;

    if (!result.success || result.successCount == 0) {
      return;
    }

    // Note: The current service implementation doesn't return the actual parsed sources
    // This would need to be enhanced to return sources for conflict resolution
    // For now, we just record the result
    final message = StringBuffer(
      '导入完成: ${result.successCount}/${result.totalCount} 个书源',
    );

    // Add warning information if present
    if (result.warnings.isNotEmpty) {
      message.write('\n⚠️ ${result.warnings.length} 个警告');
      AppLogger.instance.debug('[ImportExportProvider] Warnings:');
      for (final warning in result.warnings) {
        AppLogger.instance.debug('  - $warning');
      }
    }

    _setProgressMessage(message.toString());
  }

  /// Add import to history
  void _addToHistory(
    ImportSourceType type,
    ImportExportResult result, {
    String? url,
  }) {
    final record = ImportHistoryRecord(
      sourceType: type,
      url: url,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      success: result.success,
      totalCount: result.totalCount,
      successCount: result.successCount,
      failedCount: result.failedCount,
      errors: result.errors,
      warnings: result.warnings,
    );

    _importHistory.insert(0, record);

    // Keep only last 50 records
    if (_importHistory.length > 50) {
      _importHistory.removeRange(50, _importHistory.length);
    }

    notifyListeners();
  }

  /// Clear import history
  void clearImportHistory() {
    _importHistory.clear();
    notifyListeners();
  }

  /// Set loading state
  void _setLoading(bool loading, [String? message]) {
    _isLoading = loading;
    _progressMessage = message;
    if (!loading) {
      _importProgress = null;
    }
    notifyListeners();
  }

  /// Update progress message
  void _setProgressMessage(String message) {
    _progressMessage = message;
    notifyListeners();
  }

  /// Clear error
  void clearError() {
    _lastResult = null;
    notifyListeners();
  }

  // ==================== 预览模式方法 ====================

  /// 从URL预览导入（不直接导入，先展示预览）
  ///
  /// 解析URL内容并生成预览列表，用户可在预览中选择导入策略
  Future<int?> previewFromUrl(String url) => _preview(
    ImportSourceType.url,
    '正在从URL下载...',
    (onProgress) => _service.fetchContentFromUrl(url, onProgress: onProgress),
    sourceUrl: url,
  );

  /// 从文件预览导入（不直接导入，先展示预览）
  ///
  /// 读取文件内容并生成预览列表，用户可在预览中选择导入策略
  /// [filePath] 文件路径，如果为null则弹出文件选择器
  Future<int?> previewFromFile([String? filePath]) => _preview(
    ImportSourceType.file,
    '正在读取文件...',
    (onProgress) => _service.fetchContentFromFile(
      filePath: filePath,
      onProgress: onProgress,
    ),
    sourceUrl: filePath,
  );

  /// 从文本预览导入
  Future<int?> previewFromText(
    String text, {
    ImportSourceType sourceType = ImportSourceType.clipboard,
  }) => _preview(sourceType, '正在解析文本...', (_) async => text);

  Future<int?> previewFromInput(String input, {bool scanned = false}) {
    final text = input.trim();
    final uri = text.contains('\n') || text.contains('\r')
        ? null
        : Uri.tryParse(text);
    final String? address;
    if (uri?.scheme == 'legado' &&
        uri?.host == 'import' &&
        uri?.path == '/bookSource') {
      address = uri!.queryParameters['src'] ?? '';
    } else if (uri?.scheme == 'http' || uri?.scheme == 'https') {
      address = text;
    } else {
      address = null;
    }
    if (address == null) {
      return previewFromText(
        text,
        sourceType: scanned
            ? ImportSourceType.qrcode
            : ImportSourceType.clipboard,
      );
    }
    if (!scanned) return previewFromUrl(address);
    return _preview(
      ImportSourceType.qrcode,
      '正在从URL下载...',
      (onProgress) =>
          _service.fetchContentFromUrl(address!, onProgress: onProgress),
      sourceUrl: address,
    );
  }

  /// Check after awaiting a preview, before presenting its result. A completed
  /// request can be superseded before the caller resumes.
  bool isCurrentPreviewRequest(int? request) => request == _previewRequest;

  Future<int?> _preview(
    ImportSourceType sourceType,
    String loadingMessage,
    Future<String> Function(void Function(String)) readContent, {
    String? sourceUrl,
  }) async {
    final request = ++_previewRequest;
    _clearPreview();
    _lastResult = null;
    _setLoading(true, loadingMessage);

    void onProgress(String message) {
      if (request == _previewRequest) _setProgressMessage(message);
    }

    try {
      final content = await readContent(onProgress);
      if (request != _previewRequest) return null;
      final preview = await _service.parseAndPreview(
        content,
        onProgress: onProgress,
      );
      if (request != _previewRequest) return null;

      if (preview.isEmpty) {
        _lastResult = ImportExportResult(
          success: false,
          message: preview.errors.isEmpty ? '没有解析到有效的书源' : preview.errors.first,
          errors: preview.errors,
          totalCount: preview.errors.length,
          failedCount: preview.errors.length,
        );
      } else {
        _previewResult = preview;
        _isInPreviewMode = true;
        _previewSourceType = sourceType;
        _previewSourceUrl = sourceUrl;
      }
    } catch (e) {
      if (request != _previewRequest) return null;
      _lastResult = ImportExportResult(success: false, message: '预览失败: $e');
      AppLogger.instance.debug('[ImportExportProvider] Preview error: $e');
    } finally {
      if (request == _previewRequest) _setLoading(false);
    }
    return request == _previewRequest ? request : null;
  }

  /// Start review with existing rules kept and duplicate candidates unchecked.
  void preparePreviewForReview(int request) {
    final items = _previewResult?.items;
    if (!isCurrentPreviewRequest(request) || items == null) return;
    final seen = <String>{};
    final duplicates = <String>{};
    for (final item in items) {
      if (!seen.add(item.displayUrl)) duplicates.add(item.displayUrl);
    }
    for (final item in items) {
      if (item.hasConflict) item.selectedAction = ImportAction.keep;
      if (!item.shouldImport || duplicates.contains(item.displayUrl)) {
        item.isSelected = false;
      }
    }
    notifyListeners();
  }

  void _clearPreview() {
    _previewResult = null;
    _isInPreviewMode = false;
    _previewSourceType = null;
    _previewSourceUrl = null;
  }

  /// 确认并执行导入（基于预览选择）
  ///
  /// 用户在预览界面完成选择后调用此方法执行实际导入
  Future<void> confirmImport() async {
    if (_isLoading) return;
    if (_previewResult == null || _previewResult!.items.isEmpty) {
      _lastResult ??= ImportExportResult(success: false, message: '没有可导入的书源');
      notifyListeners();
      return;
    }

    _setLoading(true, '正在导入...');

    try {
      final preview = _previewResult!;
      final result = await _service.applyImportDecisions(
        preview.items,
        onProgress: (message) {
          _setProgressMessage(message);
        },
      );

      final report = result.withPreviewIssues(preview.errors, preview.warnings);
      _lastResult = report;

      // 添加到历史记录，使用正确的导入来源类型
      if (result.success) {
        final sourceType = _previewSourceType ?? ImportSourceType.clipboard;
        _addToHistory(sourceType, report, url: _previewSourceUrl);
      }

      // 清除预览状态
      _clearPreview();
    } catch (e) {
      _lastResult = ImportExportResult(success: false, message: '导入失败: $e');
      AppLogger.instance.debug(
        '[ImportExportProvider] Confirm import error: $e',
      );
    } finally {
      _setLoading(false);
    }
  }

  /// 取消预览模式
  void cancelPreview() {
    _clearPreview();
    _lastResult = null;
    notifyListeners();
  }

  /// 更新预览条目的选中状态
  void updatePreviewItemSelection(int index, bool isSelected) {
    if (_previewResult != null && index < _previewResult!.items.length) {
      _previewResult!.items[index].isSelected = isSelected;
      notifyListeners();
    }
  }

  /// 更新预览条目的导入动作
  void updatePreviewItemAction(int index, ImportAction action) {
    if (_previewResult != null && index < _previewResult!.items.length) {
      _previewResult!.items[index].selectedAction = action;
      notifyListeners();
    }
  }

  /// 全选/取消全选预览条目
  void selectAllPreviewItems(bool select) {
    if (_previewResult != null) {
      for (final item in _previewResult!.items) {
        item.isSelected = select;
      }
      notifyListeners();
    }
  }

  /// 按动作类型筛选并选中
  void selectPreviewItemsByAction(ImportAction action) {
    if (_previewResult != null) {
      for (final item in _previewResult!.items) {
        item.isSelected = item.suggestedAction == action;
      }
      notifyListeners();
    }
  }

  /// 获取预览统计信息
  Map<String, int> getPreviewStats() {
    if (_previewResult == null) {
      return {'total': 0, 'selected': 0, 'new': 0, 'update': 0, 'keep': 0};
    }

    final items = _previewResult!.items;
    return {
      'total': items.length,
      'selected': items.where((i) => i.isSelected && i.shouldImport).length,
      'new': items.where((i) => i.suggestedAction == ImportAction.add).length,
      'update': items
          .where((i) => i.suggestedAction == ImportAction.update)
          .length,
      'keep': items.where((i) => i.suggestedAction == ImportAction.keep).length,
      'conflict': items.where((i) => i.hasConflict).length,
    };
  }

  @override
  void dispose() {
    _previewRequest++;
    _service.dispose();
    super.dispose();
  }
}

/// Conflict resolution strategy
enum ConflictResolution {
  ask, // Ask user for each conflict
  skip, // Skip existing sources
  replace, // Replace existing sources
  merge, // Merge with existing sources
}
