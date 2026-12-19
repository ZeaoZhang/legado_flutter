/// 搜索编排器模块
///
/// ## 灰度发布方案
///
/// ### 阶段 1：内部验证（1-2 天）
/// 1. 默认保持 `SearchOrchestratorMode.dualPass`
/// 2. 开发/测试环境验证核心功能：
///    - Quick Pass 提前达标
///    - Background Pass 继续补充
///    - 健康度排序与降级过滤
///    - 取消搜索
/// 3. 通过 `SearchMetrics` 收集指标：TTFR、成功率、取消命中率
///
/// ### 阶段 2：小范围灰度（3-5 天）
/// 1. 对部分用户启用新搜索模式（可通过远程配置/用户设置）
/// 2. 对比新旧模式指标：
///    - TTFR（首个结果时间）：新模式应更短
///    - 最终结果数：应相当
///    - 成功率：应相当或更高
///    - 用户取消率：新模式应更低（更快出结果）
/// 3. 收集用户反馈，关注搜索体验
///
/// ### 阶段 3：全量发布
/// 1. 逐步扩大灰度范围至 100%
/// 2. 监控线上指标，确认稳定
/// 3. 保留 `legacy` 模式代码至少一个版本周期
///
/// ## 回滚预案
///
/// ### 触发条件（满足任一）
/// - TTFR 劣化超过 50%
/// - 搜索成功率下降超过 10%
/// - 用户投诉量异常升高
/// - 出现崩溃或严重 bug
///
/// ### 回滚步骤
/// ```dart
/// // 方式 1：切换到旧模式配置
/// final config = SearchOrchestratorConfig.legacy();
/// final orchestrator = SearchOrchestrator(config: config, ...);
///
/// // 方式 2：远程配置开关
/// final mode = remoteConfig.getBool('use_new_search')
///     ? SearchOrchestratorMode.dualPass
///     : SearchOrchestratorMode.legacy;
/// final config = SearchOrchestratorConfig(mode: mode, ...);
/// ```
///
/// ### 回滚验证
/// 1. 验证 legacy 模式功能正常
/// 2. 确认指标恢复到基线水平
/// 3. 分析问题根因，修复后再次灰度
///
/// ## 指标监控
///
/// 使用 `SearchMetrics` 类收集以下关键指标：
/// - `ttfrMs`: 首个结果返回时间（越短越好）
/// - `timeToTargetMs`: 达到目标书籍数的时间
/// - `successRate`: 书源搜索成功率
/// - `cancelHitRate`: 取消命中率（Quick Pass 达标后取消的比例）
/// - `quickPassEarlyExit`: Quick Pass 是否提前达标
///
/// 示例：
/// ```dart
/// final metrics = orchestrator.metrics;
/// print('TTFR: ${metrics?.ttfrMs}ms');
/// print('Success Rate: ${(metrics?.successRate ?? 0) * 100}%');
/// ```
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/apis/source/source_health_manager.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/utils/utils.dart';

/// 搜索指标数据
///
/// 用于可观测性，收集以下关键指标：
/// - TTFR (Time To First Result): 首个结果返回时间
/// - TTN (Time To N): 达到 N 本书的时间
/// - 各阶段耗时与成功率
/// - 取消命中率
class SearchMetrics {
  /// 搜索开始时间
  final DateTime startTime;

  /// 搜索结束时间
  DateTime? endTime;

  /// 首个结果返回时间（毫秒）
  int? ttfrMs;

  /// 达到目标书籍数的时间（毫秒）
  int? timeToTargetMs;

  /// Quick Pass 耗时（毫秒）
  int? quickPassDurationMs;

  /// Background Pass 耗时（毫秒）
  int? backgroundPassDurationMs;

  /// 参与搜索的总书源数
  int totalSources = 0;

  /// Quick Pass 书源数
  int quickPassSources = 0;

  /// Background Pass 书源数
  int backgroundPassSources = 0;

  /// 被降级过滤的书源数
  int degradedSkippedSources = 0;

  /// 成功的书源数
  int successfulSources = 0;

  /// 失败的书源数
  int failedSources = 0;

  /// 超时的书源数
  int timedOutSources = 0;

  /// 被取消的书源数
  int cancelledSources = 0;

  /// 最终结果数（去重后）
  int finalResultCount = 0;

  /// 原始结果数（未去重）
  int rawResultCount = 0;

  /// 搜索是否被用户取消
  bool wasCancelled = false;

  /// Quick Pass 是否提前达标
  bool quickPassEarlyExit = false;

  SearchMetrics() : startTime = DateTime.now();

  /// 记录首个结果返回
  void recordFirstResult() {
    ttfrMs ??= DateTime.now().difference(startTime).inMilliseconds;
  }

  /// 记录达到目标书籍数
  void recordTargetReached() {
    timeToTargetMs ??= DateTime.now().difference(startTime).inMilliseconds;
  }

  /// 记录 Quick Pass 完成
  void recordQuickPassComplete() {
    quickPassDurationMs = DateTime.now().difference(startTime).inMilliseconds;
  }

  /// 记录搜索完成
  void recordComplete() {
    endTime = DateTime.now();
    if (quickPassDurationMs != null) {
      backgroundPassDurationMs =
          endTime!.difference(startTime).inMilliseconds - quickPassDurationMs!;
    }
  }

  /// 总耗时（毫秒）
  int get totalDurationMs =>
      (endTime ?? DateTime.now()).difference(startTime).inMilliseconds;

  /// 成功率
  double get successRate {
    final total = successfulSources + failedSources + timedOutSources;
    return total > 0 ? successfulSources / total : 0.0;
  }

  /// 取消命中率（被取消的书源占总书源的比例）
  double get cancelHitRate {
    return totalSources > 0 ? cancelledSources / totalSources : 0.0;
  }

  /// 导出为 Map（用于日志或上报）
  Map<String, dynamic> toMap() {
    return {
      'ttfr_ms': ttfrMs,
      'time_to_target_ms': timeToTargetMs,
      'quick_pass_duration_ms': quickPassDurationMs,
      'background_pass_duration_ms': backgroundPassDurationMs,
      'total_duration_ms': totalDurationMs,
      'total_sources': totalSources,
      'quick_pass_sources': quickPassSources,
      'background_pass_sources': backgroundPassSources,
      'degraded_skipped_sources': degradedSkippedSources,
      'successful_sources': successfulSources,
      'failed_sources': failedSources,
      'timed_out_sources': timedOutSources,
      'cancelled_sources': cancelledSources,
      'success_rate': successRate,
      'cancel_hit_rate': cancelHitRate,
      'final_result_count': finalResultCount,
      'raw_result_count': rawResultCount,
      'was_cancelled': wasCancelled,
      'quick_pass_early_exit': quickPassEarlyExit,
    };
  }

  @override
  String toString() {
    return 'SearchMetrics('
        'ttfr=${ttfrMs}ms, '
        'timeToTarget=${timeToTargetMs}ms, '
        'total=${totalDurationMs}ms, '
        'sources=$totalSources, '
        'success=${(successRate * 100).toStringAsFixed(1)}%, '
        'cancelRate=${(cancelHitRate * 100).toStringAsFixed(1)}%, '
        'results=$finalResultCount)';
  }
}

/// 搜索阶段枚举
enum SearchPhase {
  /// 快速阶段：高优书源并发，快速返回 N 本书
  quick,

  /// 后台阶段：剩余书源继续搜索
  background,

  /// 已完成
  completed,

  /// 已取消
  cancelled,
}

/// 单个书源的搜索状态
class SourceSearchState {
  final BookSource source;
  final DateTime startTime;
  DateTime? endTime;
  bool isCompleted;
  bool isSuccess;
  int resultCount;
  String? error;

  SourceSearchState({
    required this.source,
    required this.startTime,
    this.endTime,
    this.isCompleted = false,
    this.isSuccess = false,
    this.resultCount = 0,
    this.error,
  });

  Duration get elapsed => (endTime ?? DateTime.now()).difference(startTime);

  void complete({bool success = true, int count = 0, String? errorMsg}) {
    endTime = DateTime.now();
    isCompleted = true;
    isSuccess = success;
    resultCount = count;
    error = errorMsg;
  }
}

/// 搜索编排模式
enum SearchOrchestratorMode {
  /// 新模式：Quick/Background Pass 双阶段搜索
  /// - Quick Pass: 高优书源并发，快速返回去重后 N 本书
  /// - Background Pass: 剩余书源继续搜索，逐步补充
  /// - 支持健康度排序和降级过滤
  dualPass,

  /// 旧模式：传统并发搜索
  /// - 所有书源并发搜索
  /// - 无 Quick/Background 阶段划分
  /// - 用于回滚和对比测试
  legacy,
}

/// 搜索编排器配置
class SearchOrchestratorConfig {
  /// 全局最大并发数
  final int maxConcurrency;

  /// 单源超时时间
  final Duration sourceTimeout;

  /// Quick Pass 目标：去重后达到 N 本书即结束
  final int quickPassTargetBooks;

  /// Quick Pass 最大书源数（即使未达标也结束 Quick Pass）
  final int quickPassMaxSources;

  /// 每个书源最大返回书籍数
  final int maxBooksPerSource;

  /// 是否启用精确搜索
  final bool precisionSearch;

  /// 是否启用健康度排序（Quick Pass 优先高健康度书源）
  final bool enableHealthSort;

  /// 是否启用降级过滤（Background Pass 跳过降级书源）
  final bool enableDegradedFilter;

  /// 搜索编排模式
  /// - dualPass: 新的双阶段搜索（默认）
  /// - legacy: 传统并发搜索（用于回滚）
  final SearchOrchestratorMode mode;

  const SearchOrchestratorConfig({
    this.maxConcurrency = 16,
    this.sourceTimeout = const Duration(seconds: 5),
    this.quickPassTargetBooks = 20,
    this.quickPassMaxSources = 10,
    this.maxBooksPerSource = 5,
    this.precisionSearch = false,
    this.enableHealthSort = true,
    this.enableDegradedFilter = true,
    this.mode = SearchOrchestratorMode.dualPass,
  });

  /// 创建旧模式配置（用于回滚）
  factory SearchOrchestratorConfig.legacy({
    int maxConcurrency = 16,
    Duration sourceTimeout = const Duration(seconds: 5),
    bool precisionSearch = false,
  }) {
    return SearchOrchestratorConfig(
      maxConcurrency: maxConcurrency,
      sourceTimeout: sourceTimeout,
      precisionSearch: precisionSearch,
      mode: SearchOrchestratorMode.legacy,
      // 旧模式下这些参数不生效，但需要设置合理默认值
      quickPassMaxSources: 1000, // 足够大，实际上全部作为"Quick Pass"
      quickPassTargetBooks: 1000, // 足够大，不会提前结束
      enableHealthSort: false, // 禁用健康度排序
      enableDegradedFilter: false, // 禁用降级过滤
    );
  }
}

/// 搜索进度回调数据
class SearchProgress {
  final SearchPhase phase;
  final int completedSources;
  final int totalSources;
  final int currentResultCount;
  final int deduplicatedCount;
  final Duration elapsed;
  final SourceSearchState? latestSourceState;

  const SearchProgress({
    required this.phase,
    required this.completedSources,
    required this.totalSources,
    required this.currentResultCount,
    required this.deduplicatedCount,
    required this.elapsed,
    this.latestSourceState,
  });

  double get progress =>
      totalSources > 0 ? completedSources / totalSources : 0.0;
}

/// 搜索编排器
///
/// 实现 Quick/Background Pass 双阶段搜索策略：
/// - Quick Pass: 高优书源并发，快速返回去重后 N 本书
/// - Background Pass: 剩余书源继续搜索，逐步补充
class SearchOrchestrator {
  final SearchOrchestratorConfig config;

  /// 健康度管理器
  final SourceHealthManager _healthManager = SourceHealthManager();

  /// 执行单源搜索的回调
  final Future<List<SearchBook>> Function(
    BookSource source,
    String keyword,
    CancelToken cancelToken,
    BookSourceRequestContext requestContext,
  )
  searchSource;

  /// 进度回调
  final void Function(SearchProgress progress)? onProgress;

  /// 结果回调（增量）
  final void Function(List<SearchBook> books, SearchPhase phase)? onResults;

  /// Quick Pass 结束回调
  final void Function(List<SearchBook> books)? onQuickPassComplete;

  SearchOrchestrator({
    required this.config,
    required this.searchSource,
    this.onProgress,
    this.onResults,
    this.onQuickPassComplete,
  });

  /// 当前搜索阶段
  SearchPhase _phase = SearchPhase.quick;
  SearchPhase get phase => _phase;

  /// 主取消令牌
  CancelToken? _masterCancelToken;

  /// 各书源的取消令牌
  final Map<String, CancelToken> _sourceCancelTokens = {};

  /// 各书源的搜索状态
  final Map<String, SourceSearchState> _sourceStates = {};

  /// 所有搜索结果（未去重）
  final List<SearchBook> _allResults = [];

  /// 去重后的结果
  List<SearchBook> _deduplicatedResults = [];

  /// 开始时间
  DateTime? _startTime;

  /// 并发控制信号量
  int _runningCount = 0;

  /// 搜索指标
  SearchMetrics? _metrics;

  /// 是否已取消
  bool get isCancelled =>
      _masterCancelToken?.isCancelled ??
      false || _phase == SearchPhase.cancelled;

  /// 获取去重后的结果
  List<SearchBook> get results => List.unmodifiable(_deduplicatedResults);

  /// 获取所有书源状态
  Map<String, SourceSearchState> get sourceStates =>
      Map.unmodifiable(_sourceStates);

  /// 获取搜索指标（搜索完成后可用）
  SearchMetrics? get metrics => _metrics;

  /// 执行搜索
  ///
  /// [keyword] 搜索关键词
  /// [sources] 参与搜索的书源列表（已按优先级排序）
  Future<List<SearchBook>> search(
    String keyword,
    List<BookSource> sources,
  ) async {
    if (sources.isEmpty) {
      return [];
    }

    _reset();
    _startTime = DateTime.now();
    _masterCancelToken = CancelToken();

    // 初始化搜索指标
    _metrics = SearchMetrics();

    // 根据模式选择不同的搜索策略
    if (config.mode == SearchOrchestratorMode.legacy) {
      // 旧模式：所有书源一起搜索
      return _searchLegacy(keyword, sources);
    }

    // 新模式：Quick/Background Pass 双阶段搜索

    // 按健康度排序书源（如果启用）
    List<BookSource> sortedSources = sources;
    if (config.enableHealthSort) {
      sortedSources = _healthManager.sortByHealth(sources);
    }

    // 分割书源：Quick Pass 使用前 N 个高优书源
    final quickPassSources = sortedSources
        .take(config.quickPassMaxSources)
        .toList();
    var backgroundSources = sortedSources
        .skip(config.quickPassMaxSources)
        .toList();

    // Background Pass 过滤降级书源（如果启用）
    int degradedCount = 0;
    if (config.enableDegradedFilter) {
      final originalCount = backgroundSources.length;
      backgroundSources = _healthManager.filterDegraded(backgroundSources);
      degradedCount = originalCount - backgroundSources.length;
    }

    // 记录书源分布指标
    _metrics!.totalSources = sources.length;
    _metrics!.quickPassSources = quickPassSources.length;
    _metrics!.backgroundPassSources = backgroundSources.length;
    _metrics!.degradedSkippedSources = degradedCount;

    AppLogger.instance.info(
      '[SearchOrchestrator] 开始搜索(DualPass): keyword=$keyword, '
      'quickPassSources=${quickPassSources.length}, '
      'backgroundSources=${backgroundSources.length}, '
      'degradedSkipped=$degradedCount',
    );

    // === Quick Pass ===
    _phase = SearchPhase.quick;
    await _executePhase(keyword, quickPassSources);

    // 检查是否已取消
    if (isCancelled) {
      _phase = SearchPhase.cancelled;
      _metrics!.wasCancelled = true;
      _finalizeMetrics();
      return _deduplicatedResults;
    }

    // Quick Pass 结束回调
    onQuickPassComplete?.call(_deduplicatedResults);

    // 记录 Quick Pass 完成时间
    _metrics!.recordQuickPassComplete();

    AppLogger.instance.info(
      '[SearchOrchestrator] Quick Pass 完成: '
      'results=${_deduplicatedResults.length}, '
      'elapsed=${DateTime.now().difference(_startTime!).inMilliseconds}ms',
    );

    // === Background Pass ===
    if (backgroundSources.isNotEmpty && !isCancelled) {
      _phase = SearchPhase.background;
      await _executePhase(keyword, backgroundSources);
    }

    // 最终状态
    _phase = isCancelled ? SearchPhase.cancelled : SearchPhase.completed;
    _metrics!.wasCancelled = isCancelled;

    // 完成指标记录
    _finalizeMetrics();

    AppLogger.instance.info(
      '[SearchOrchestrator] 搜索完成: '
      'phase=$_phase, '
      'totalResults=${_deduplicatedResults.length}, '
      'elapsed=${DateTime.now().difference(_startTime!).inMilliseconds}ms, '
      'metrics=$_metrics',
    );

    return _deduplicatedResults;
  }

  /// 完成指标统计
  void _finalizeMetrics() {
    if (_metrics == null) return;

    // 统计各类型书源数
    for (final state in _sourceStates.values) {
      if (state.isCompleted) {
        if (state.isSuccess) {
          _metrics!.successfulSources++;
        } else if (state.error == '已取消') {
          _metrics!.cancelledSources++;
        } else if (state.error?.contains('超时') == true) {
          _metrics!.timedOutSources++;
        } else {
          _metrics!.failedSources++;
        }
      }
    }

    // 记录结果数
    _metrics!.rawResultCount = _allResults.length;
    _metrics!.finalResultCount = _deduplicatedResults.length;

    // 记录完成
    _metrics!.recordComplete();
  }

  /// 旧模式搜索：所有书源并发搜索
  ///
  /// 用于回滚和对比测试，不区分 Quick/Background Pass
  Future<List<SearchBook>> _searchLegacy(
    String keyword,
    List<BookSource> sources,
  ) async {
    // 记录书源分布指标（旧模式：全部作为 Quick Pass）
    _metrics!.totalSources = sources.length;
    _metrics!.quickPassSources = sources.length;
    _metrics!.backgroundPassSources = 0;
    _metrics!.degradedSkippedSources = 0;

    AppLogger.instance.info(
      '[SearchOrchestrator] 开始搜索(Legacy): keyword=$keyword, '
      'sources=${sources.length}',
    );

    // 旧模式：所有书源一起执行，不分阶段
    _phase = SearchPhase.quick;
    await _executePhase(keyword, sources);

    // 最终状态
    _phase = isCancelled ? SearchPhase.cancelled : SearchPhase.completed;
    _metrics!.wasCancelled = isCancelled;

    // 完成指标记录
    _finalizeMetrics();

    AppLogger.instance.info(
      '[SearchOrchestrator] 搜索完成(Legacy): '
      'phase=$_phase, '
      'totalResults=${_deduplicatedResults.length}, '
      'elapsed=${DateTime.now().difference(_startTime!).inMilliseconds}ms, '
      'metrics=$_metrics',
    );

    return _deduplicatedResults;
  }

  /// 执行一个阶段的搜索
  Future<void> _executePhase(String keyword, List<BookSource> sources) async {
    if (sources.isEmpty) return;

    final completer = Completer<void>();
    final pendingSources = List<BookSource>.from(sources);
    int completedCount = 0;
    int totalToComplete = sources.length;

    void checkCompletion() {
      // 当所有任务完成，或没有待处理且没有运行中的任务时完成
      final allDone = completedCount >= totalToComplete;
      final nothingPending = pendingSources.isEmpty && _runningCount == 0;
      if ((allDone || nothingPending) && !completer.isCompleted) {
        completer.complete();
      }
    }

    void startNextSource() {
      if (isCancelled) {
        // 取消时，直接完成
        if (!completer.isCompleted && _runningCount == 0) {
          completer.complete();
        }
        return;
      }

      // Quick Pass 提前结束条件：达到目标书籍数
      if (_phase == SearchPhase.quick &&
          _deduplicatedResults.length >= config.quickPassTargetBooks) {
        // 记录达标时间和提前退出标记
        _metrics?.recordTargetReached();
        _metrics?.quickPassEarlyExit = true;

        // 取消剩余的 Quick Pass 搜索
        for (final source in pendingSources) {
          _sourceCancelTokens[source.bookSourceUrl]?.cancel('Quick Pass 已达标');
        }
        // 更新需要完成的总数
        totalToComplete = completedCount + _runningCount;
        pendingSources.clear();
        checkCompletion();
        return;
      }

      // 并发控制
      while (_runningCount < config.maxConcurrency &&
          pendingSources.isNotEmpty) {
        final source = pendingSources.removeAt(0);
        _runningCount++;

        _searchSingleSource(keyword, source).then((_) {
          _runningCount--;
          completedCount++;
          _notifyProgress();
          startNextSource();
          checkCompletion();
        });
      }
    }

    // 启动初始并发
    startNextSource();

    await completer.future;
  }

  /// 搜索单个书源
  Future<void> _searchSingleSource(String keyword, BookSource source) async {
    final sourceUrl = source.bookSourceUrl;
    final cancelToken = CancelToken();
    _sourceCancelTokens[sourceUrl] = cancelToken;

    final state = SourceSearchState(source: source, startTime: DateTime.now());
    _sourceStates[sourceUrl] = state;

    // 创建请求上下文
    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: config.sourceTimeout,
      bookSourceUrl: sourceUrl,
      requestType: 'search',
    );

    try {
      // 带超时的搜索
      final results =
          await searchSource(
            source,
            keyword,
            cancelToken,
            requestContext,
          ).timeout(
            config.sourceTimeout,
            onTimeout: () {
              cancelToken.cancel('搜索超时');
              throw TimeoutException('书源 ${source.bookSourceName} 搜索超时');
            },
          );

      // 精确搜索过滤
      final filteredResults = _filterResults(results, keyword);

      // 更新状态
      state.complete(success: true, count: filteredResults.length);

      // 记录健康状态：成功
      _healthManager.recordSuccess(sourceUrl, state.elapsed.inMilliseconds);

      // 累积结果
      if (filteredResults.isNotEmpty) {
        // 记录首个结果返回时间（TTFR）
        if (_allResults.isEmpty) {
          _metrics?.recordFirstResult();
        }

        _allResults.addAll(filteredResults);
        _deduplicatedResults = _deduplicateResults(_allResults);
        onResults?.call(filteredResults, _phase);
      }

      AppLogger.instance.debug(
        '[SearchOrchestrator] 书源 ${source.bookSourceName} 完成: '
        'results=${filteredResults.length}, elapsed=${state.elapsed.inMilliseconds}ms',
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        state.complete(success: false, errorMsg: '已取消');
        // 取消不记录健康状态
        AppLogger.instance.debug(
          '[SearchOrchestrator] 书源 ${source.bookSourceName} 已取消',
        );
      } else {
        state.complete(success: false, errorMsg: e.message);
        // 记录健康状态：失败
        _healthManager.recordFailure(sourceUrl);
        AppLogger.instance.debug(
          '[SearchOrchestrator] 书源 ${source.bookSourceName} 失败: ${e.message}',
        );
      }
    } on TimeoutException catch (e) {
      state.complete(success: false, errorMsg: e.message);
      // 记录健康状态：超时
      _healthManager.recordTimeout(sourceUrl);
      AppLogger.instance.debug(
        '[SearchOrchestrator] 书源 ${source.bookSourceName} 超时',
      );
    } catch (e) {
      state.complete(success: false, errorMsg: e.toString());
      // 记录健康状态：失败
      _healthManager.recordFailure(sourceUrl);
      AppLogger.instance.debug(
        '[SearchOrchestrator] 书源 ${source.bookSourceName} 异常: $e',
      );
    } finally {
      _sourceCancelTokens.remove(sourceUrl);
    }
  }

  /// 过滤搜索结果（精确搜索）
  List<SearchBook> _filterResults(List<SearchBook> results, String keyword) {
    if (!config.precisionSearch) {
      return results;
    }

    final normalizedKeyword = _normalizeString(keyword);
    return results.where((book) {
      final normalizedName = _normalizeString(book.name);
      return normalizedName.startsWith(normalizedKeyword) ||
          normalizedName == normalizedKeyword;
    }).toList();
  }

  /// 去重搜索结果
  List<SearchBook> _deduplicateResults(List<SearchBook> results) {
    final Map<String, SearchBook> deduped = {};

    for (final book in results) {
      final key = _buildDedupKey(book);
      if (deduped.containsKey(key)) {
        // 合并书源
        final existing = deduped[key]!;
        final mergedOrigins = Set<String>.from(existing.origins)
          ..addAll(book.origins);
        deduped[key] = existing.copyWith(origins: mergedOrigins);
      } else {
        deduped[key] = book;
      }
    }

    return deduped.values.toList();
  }

  /// 构建去重键
  String _buildDedupKey(SearchBook book) {
    final name = _normalizeString(book.name);
    final author = _normalizeString(book.author);
    return '$name|$author';
  }

  /// 规范化字符串（用于比较）
  String _normalizeString(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\u3000]+'), '') // 移除空白
        .replaceAll(
          RegExp(
            r'[【】\[\]()（）《》<>""'
            '"\']',
          ),
          '',
        ); // 移除标点
  }

  /// 通知进度
  void _notifyProgress() {
    final completedCount = _sourceStates.values
        .where((s) => s.isCompleted)
        .length;
    final totalCount = _sourceStates.length;

    onProgress?.call(
      SearchProgress(
        phase: _phase,
        completedSources: completedCount,
        totalSources: totalCount,
        currentResultCount: _allResults.length,
        deduplicatedCount: _deduplicatedResults.length,
        elapsed: DateTime.now().difference(_startTime ?? DateTime.now()),
        latestSourceState: _sourceStates.values.lastOrNull,
      ),
    );
  }

  /// 取消搜索
  void cancel([String? reason]) {
    _phase = SearchPhase.cancelled;
    _masterCancelToken?.cancel(reason ?? '用户取消');

    // 取消所有书源
    for (final token in _sourceCancelTokens.values) {
      token.cancel(reason ?? '用户取消');
    }
    _sourceCancelTokens.clear();

    AppLogger.instance.info('[SearchOrchestrator] 搜索已取消: $reason');
  }

  /// 重置状态
  void _reset() {
    _phase = SearchPhase.quick;
    _masterCancelToken = null;
    _sourceCancelTokens.clear();
    _sourceStates.clear();
    _allResults.clear();
    _deduplicatedResults.clear();
    _startTime = null;
    _runningCount = 0;
    _metrics = null;
  }

  /// 释放资源
  void dispose() {
    cancel('Orchestrator disposed');
    _reset();
  }
}
