import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cancellation_manager.dart';
import 'dart:async';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// Validation filter options
enum ValidationFilter { all, success, failed, pending }

/// Validation provider for managing book source validation state
class BookSourceValidationProvider extends ChangeNotifier {
  final BookSourceValidationService? _injectedService;
  BookSourceValidationService get _validationService =>
      _injectedService ?? BookSourceValidationService.instance;

  BookSourceValidationProvider({BookSourceValidationService? validationService})
    : _injectedService = validationService;
  final DatabaseService _databaseService = DatabaseService();

  /// 请求取消管理器
  final CancellationManager _cancellation = CancellationManager();

  // Validation state
  bool _isValidating = false;
  double _progress = 0.0;
  int _completedCount = 0;
  int _totalCount = 0;

  // Validation results
  final Map<String, ValidationResult> _results = {};
  final List<String> _currentlyValidating = [];

  // Filter and settings
  ValidationFilter _filter = ValidationFilter.all;
  ValidationConfig _config = const ValidationConfig();
  int _concurrency = 3;
  bool _autoDisableOnFailure = false;
  int _autoDisableThreshold = 3;

  // Statistics
  int _successCount = 0;
  int _failedCount = 0;
  int _disabledCount = 0;

  // Failure tracking for auto-disable
  final Map<String, int> _failureCount = {};

  // Getters
  bool get isValidating => _isValidating;
  double get progress => _progress;
  int get completedCount => _completedCount;
  int get totalCount => _totalCount;
  List<ValidationResult> get results => _getFilteredResults();
  List<ValidationResult> get allResults => _results.values.toList();
  List<String> get currentlyValidating =>
      List.unmodifiable(_currentlyValidating);
  ValidationFilter get filter => _filter;
  ValidationConfig get config => _config;
  int get concurrency => _concurrency;
  bool get autoDisableOnFailure => _autoDisableOnFailure;
  int get autoDisableThreshold => _autoDisableThreshold;

  // Statistics getters
  int get successCount => _successCount;
  int get failedCount => _failedCount;
  int get disabledCount => _disabledCount;
  int get pendingCount => _totalCount - _completedCount;

  bool get canStart => !_isValidating && _totalCount > 0;
  bool get canCancel => _isValidating;

  /// Initialize validation for sources
  void initialize({
    required List<BookSource> sources,
    ValidationConfig? config,
    int? concurrency,
    bool? autoDisableOnFailure,
    int? autoDisableThreshold,
  }) {
    _totalCount = sources.length;
    _completedCount = 0;
    _progress = 0.0;
    _results.clear();
    _currentlyValidating.clear();

    if (config != null) _config = config;
    if (concurrency != null) _concurrency = concurrency;
    if (autoDisableOnFailure != null) {
      _autoDisableOnFailure = autoDisableOnFailure;
    }
    if (autoDisableThreshold != null) {
      _autoDisableThreshold = autoDisableThreshold;
    }

    _resetStatistics();
    notifyListeners();
  }

  /// Start batch validation
  Future<void> startValidation(List<BookSource> sources) async {
    if (_isValidating) return;

    // 创建取消令牌
    final cancelToken = _cancellation.createToken('batch_validation');

    try {
      _isValidating = true;
      notifyListeners();

      await _validationService.validateSources(
        sources,
        config: _config,
        concurrency: _concurrency,
        onSourceCompleted: (result) {
          if (!cancelToken.isCancelled) {
            _handleSourceCompleted(result, cancelToken);
          }
        },
        onProgress: (progress) {
          if (!cancelToken.isCancelled) _handleProgressUpdate(progress);
        },
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        AppLogger.instance.debug('[Validation] Batch validation cancelled');
      } else {
        AppLogger.instance.debug('[Validation] Dio error: $e');
      }
    } catch (e) {
      AppLogger.instance.debug(
        '[Validation] Error during batch validation: $e',
      );
    } finally {
      if (!cancelToken.isCancelled) {
        _isValidating = false;
        notifyListeners();
      }
    }
  }

  /// Validate a single source
  Future<void> validateSource(BookSource source) async {
    // 创建取消令牌
    final cancelToken = _cancellation.createToken(
      'validate_${source.bookSourceUrl}',
      scope: 'validation',
    );

    try {
      if (!_currentlyValidating.contains(source.bookSourceUrl)) {
        _currentlyValidating.add(source.bookSourceUrl);
      }
      notifyListeners();

      final result = await _validationService.validateSource(
        source,
        config: _config,
        onProgress: (message) {
          AppLogger.instance.debug(
            '[Validation] ${source.bookSourceName}: $message',
          );
        },
        cancelToken: cancelToken,
      );

      if (!cancelToken.isCancelled) _handleSourceCompleted(result, cancelToken);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        AppLogger.instance.debug(
          '[Validation] Validation cancelled for ${source.bookSourceName}',
        );
      } else {
        AppLogger.instance.debug(
          '[Validation] Dio error validating ${source.bookSourceName}: $e',
        );
      }
    } catch (e) {
      AppLogger.instance.debug(
        '[Validation] Error validating source ${source.bookSourceName}: $e',
      );
    } finally {
      if (!cancelToken.isCancelled) {
        _currentlyValidating.remove(source.bookSourceUrl);
        notifyListeners();
      }
    }
  }

  /// Cancel ongoing validation
  void cancelValidation() {
    if (!_isValidating) return;

    // 取消所有进行中的请求
    _cancellation.cancelAll(reason: 'User cancelled validation');

    _isValidating = false;
    _currentlyValidating.clear();
    notifyListeners();
  }

  /// Set filter
  void setFilter(ValidationFilter filter) {
    _filter = filter;
    notifyListeners();
  }

  /// Set concurrency
  void setConcurrency(int value) {
    if (value < 1 || value > 10) return;
    _concurrency = value;
    notifyListeners();
  }

  /// Set auto-disable settings
  void setAutoDisable({bool? enabled, int? threshold}) {
    if (enabled != null) _autoDisableOnFailure = enabled;
    if (threshold != null && threshold > 0) _autoDisableThreshold = threshold;
    notifyListeners();
  }

  /// Set validation config
  void setConfig(ValidationConfig config) {
    _config = config;
    notifyListeners();
  }

  /// Get result for a specific source
  ValidationResult? getResult(String sourceUrl) {
    return _results[sourceUrl];
  }

  /// Clear all results
  void clearResults() {
    _results.clear();
    _completedCount = 0;
    _resetStatistics();
    notifyListeners();
  }

  /// Clear result for a specific source
  void clearResult(String sourceUrl) {
    final result = _results.remove(sourceUrl);
    if (result != null) {
      _completedCount--;
      _updateStatisticsOnRemove(result);
    }
    notifyListeners();
  }

  /// Retry failed validations
  Future<void> retryFailed(List<BookSource> allSources) async {
    final failedSourceUrls = _results.values
        .where((r) => r.isFailure)
        .map((r) => r.sourceUrl)
        .toSet();

    final failedSources = allSources
        .where((s) => failedSourceUrls.contains(s.bookSourceUrl))
        .toList();

    if (failedSources.isEmpty) return;

    await startValidation(failedSources);
  }

  /// Export validation report
  String exportReport() {
    final buffer = StringBuffer();
    buffer.writeln('# 书源验证报告');
    buffer.writeln('## 统计信息');
    buffer.writeln('- 总计: $_totalCount');
    buffer.writeln('- 成功: $_successCount');
    buffer.writeln('- 失败: $_failedCount');
    final unresolved = _results.values.where((r) => !r.isValid && !r.isFailure);
    buffer.writeln('- 未确定或需登录: ${unresolved.length}');
    buffer.writeln('- 已禁用: $_disabledCount');
    buffer.writeln(
      '- 成功率: ${(_totalCount == 0 ? 0.0 : _successCount / _totalCount * 100).toStringAsFixed(2)}%',
    );
    buffer.writeln();

    buffer.writeln('## 验证结果');
    buffer.writeln();

    // Success results
    final successResults = _results.values.where((r) => r.isValid).toList();
    if (successResults.isNotEmpty) {
      buffer.writeln('### 成功 (${successResults.length})');
      for (final result in successResults) {
        buffer.writeln('- ${result.sourceUrl}');
        buffer.writeln('  - 状态: ${result.status}');
        buffer.writeln('  - 响应时间: ${result.responseTime}ms');
        if (result.testResults != null) {
          buffer.writeln('  - 测试结果: ${result.testResults}');
        }
        buffer.writeln();
      }
    }

    // Failed results
    final failedResults = _results.values.where((r) => r.isFailure).toList();
    if (failedResults.isNotEmpty) {
      buffer.writeln('### 失败 (${failedResults.length})');
      for (final result in failedResults) {
        buffer.writeln('- ${result.sourceUrl}');
        buffer.writeln('  - 状态: ${result.status}');
        buffer.writeln('  - 错误信息: ${result.errorMessage ?? "无"}');
        buffer.writeln('  - 响应时间: ${result.responseTime}ms');
        buffer.writeln();
      }
    }

    if (unresolved.isNotEmpty) {
      buffer.writeln('### 未确定或需登录 (${unresolved.length})');
      for (final result in unresolved) {
        buffer.writeln('- ${result.sourceUrl}');
        buffer.writeln('  - 状态: ${result.status}');
      }
    }
    return buffer.toString();
  }

  /// Handle source validation completion
  void _handleSourceCompleted(ValidationResult result, CancelToken cancelToken) {
    final previous = _results[result.sourceUrl];
    if (previous == null) {
      _completedCount++;
    } else {
      _updateStatisticsOnRemove(previous);
    }
    _results[result.sourceUrl] = result;
    _updateStatistics(result);

    if (result.isValid) {
      _failureCount.remove(result.sourceUrl);
    } else if (_autoDisableOnFailure && result.isFailure) {
      unawaited(_handleFailureTracking(result, cancelToken));
    }

    notifyListeners();
  }

  /// Handle progress update
  void _handleProgressUpdate(double progress) {
    _progress = progress;
    notifyListeners();
  }

  /// Update statistics
  void _updateStatistics(ValidationResult result) {
    if (result.isValid) {
      _successCount++;
    } else if (result.isFailure) {
      _failedCount++;
    }
  }

  /// Update statistics when removing a result
  void _updateStatisticsOnRemove(ValidationResult result) {
    if (result.isValid) {
      _successCount = (_successCount - 1).clamp(0, _totalCount);
    } else if (result.isFailure) {
      _failedCount = (_failedCount - 1).clamp(0, _totalCount);
    }
  }

  /// Reset statistics
  void _resetStatistics() {
    _successCount = 0;
    _failedCount = 0;
    _disabledCount = 0;
  }

  /// Handle failure tracking for auto-disable
  Future<void> _handleFailureTracking(
    ValidationResult result,
    CancelToken cancelToken,
  ) async {
    final sourceUrl = result.sourceUrl;
    _failureCount[sourceUrl] = (_failureCount[sourceUrl] ?? 0) + 1;

    if (_failureCount[sourceUrl]! >= _autoDisableThreshold) {
      try {
        // Load the source from database
        final sources = await _databaseService.getAllBookSources();
        if (cancelToken.isCancelled) return;
        final source = sources.firstWhere(
          (s) => s.bookSourceUrl == sourceUrl,
          orElse: () => throw Exception('Source not found'),
        );

        if (source.enabled) {
          // Disable the source
          final updatedSource = source.copyWith(enabled: false);
          await _databaseService.updateBookSource(updatedSource);
          if (cancelToken.isCancelled) return;
          _disabledCount++;
          notifyListeners();

          AppLogger.instance.debug(
            '[Validation] Auto-disabled source: ${source.bookSourceName} '
            'after ${_failureCount[sourceUrl]} failures',
          );
        }
      } catch (e) {
        AppLogger.instance.debug(
          '[Validation] Error auto-disabling source: $e',
        );
      }
    }
  }

  /// Get filtered results based on current filter
  List<ValidationResult> _getFilteredResults() {
    switch (_filter) {
      case ValidationFilter.success:
        return _results.values.where((r) => r.isValid).toList();
      case ValidationFilter.failed:
        return _results.values.where((r) => r.isFailure).toList();
      case ValidationFilter.pending:
        return []; // No pending results in completed list
      case ValidationFilter.all:
        return _results.values.toList();
    }
  }

  @override
  void dispose() {
    // 取消所有进行中的请求
    _cancellation.cancelAll(reason: 'Provider disposed');

    _results.clear();
    _currentlyValidating.clear();
    _failureCount.clear();
    super.dispose();
  }
}

/// Extension for BookSource copyWith
extension BookSourceCopyWith on BookSource {
  BookSource copyWith({
    String? bookSourceUrl,
    String? bookSourceName,
    String? bookSourceGroup,
    int? bookSourceType,
    bool? enabled,
    int? weight,
    String? bookSourceComment,
    int? lastUpdateTime,
    String? variableComment,
    String? header,
    String? loginUrl,
    String? loginUi,
    String? loginCheckJs,
    String? coverDecodeJs,
    String? searchUrl,
    String? exploreUrl,
    // 以下规则字段在 BookSource 中是 Map<String, dynamic> 类型，不是独立的类
    // 如需修改规则，直接修改 BookSource 对应的规则 Map 即可
    // dynamic ruleSearch,
    // dynamic ruleExplore,
    // dynamic ruleBookInfo,
    // dynamic ruleToc,
    // dynamic ruleContent,
  }) {
    return BookSource(
      bookSourceUrl: bookSourceUrl ?? this.bookSourceUrl,
      bookSourceName: bookSourceName ?? this.bookSourceName,
      bookSourceGroup: bookSourceGroup ?? this.bookSourceGroup,
      bookSourceType: bookSourceType ?? this.bookSourceType,
      enabled: enabled ?? this.enabled,
      weight: weight ?? this.weight,
      bookSourceComment: bookSourceComment ?? this.bookSourceComment,
      lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
      variableComment: variableComment ?? this.variableComment,
      header: header ?? this.header,
      loginUrl: loginUrl ?? this.loginUrl,
      loginUi: loginUi ?? this.loginUi,
      loginCheckJs: loginCheckJs ?? this.loginCheckJs,
      coverDecodeJs: coverDecodeJs ?? this.coverDecodeJs,
      searchUrl: searchUrl ?? this.searchUrl,
      exploreUrl: exploreUrl ?? this.exploreUrl,
      // Keep existing rule values
      ruleSearch: ruleSearch,
      ruleExplore: ruleExplore,
      ruleBookInfo: ruleBookInfo,
      ruleToc: ruleToc,
      ruleContent: ruleContent,
    );
  }
}
