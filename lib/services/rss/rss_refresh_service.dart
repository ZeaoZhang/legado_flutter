import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'package:flutter/foundation.dart';

import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';
import 'package:legado_ios/services/rss/rss_pagination_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:legado_ios/services/rss/rss_sort_url_resolver.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:uuid/uuid.dart';

/// RSS 请求函数类型（使用 AdaptiveFetcher 的响应类型）
typedef RssFetchFn =
    Future<NetworkStrResponse> Function(
      String url, {
      Map<String, String>? headers,
    });

/// Summary of a single refresh execution.
class RssRefreshResult {
  final int fetched;
  final int inserted;
  final int updated;
  final Map<String, int> perSortCount;
  final Duration duration;
  final bool hasPaginationFailure;
  final bool hasSinglePageFailure;

  bool get hasPartialFailure => hasPaginationFailure || hasSinglePageFailure;

  const RssRefreshResult({
    required this.fetched,
    required this.inserted,
    required this.updated,
    required this.perSortCount,
    required this.duration,
    this.hasPaginationFailure = false,
    this.hasSinglePageFailure = false,
  });

  Map<String, dynamic> toJson() => {
    'fetched': fetched,
    'inserted': inserted,
    'updated': updated,
    'perSort': perSortCount,
    'durationMs': duration.inMilliseconds,
    if (hasPaginationFailure) 'hasPaginationFailure': true,
    if (hasPartialFailure) 'hasPartialFailure': true,
  };
}

enum RssRefreshStatus { queued, running, succeeded, failed }

/// Task metadata tracked by the refresh queue.
class RssRefreshTask {
  RssRefreshTask({required this.sourceUrl, this.force = false})
    : id = const Uuid().v4() {
    queuedAt = DateTime.now();
    status = RssRefreshStatus.queued;
  }

  final String id;
  final String sourceUrl;
  final bool force;

  late final DateTime queuedAt;
  DateTime? startedAt;
  DateTime? finishedAt;
  RssRefreshStatus status = RssRefreshStatus.queued;
  RssRefreshResult? result;
  String? error;

  final Completer<RssRefreshResult> _completer = Completer<RssRefreshResult>();
  bool _isCancelled = false;

  bool get isActive =>
      status == RssRefreshStatus.queued || status == RssRefreshStatus.running;

  bool get isCancelled => _isCancelled;

  Duration? get runDuration => (startedAt != null && finishedAt != null)
      ? finishedAt!.difference(startedAt!)
      : null;

  Future<RssRefreshResult> get future => _completer.future;

  void markRunning() {
    status = RssRefreshStatus.running;
    startedAt = DateTime.now();
  }

  void complete(RssRefreshResult value) {
    if (_isCancelled) return;
    status = RssRefreshStatus.succeeded;
    finishedAt = DateTime.now();
    result = value;
    if (!_completer.isCompleted) {
      _completer.complete(value);
    }
  }

  void fail(Object err, [StackTrace? stackTrace]) {
    if (_isCancelled) return;
    status = RssRefreshStatus.failed;
    finishedAt = DateTime.now();
    error = err.toString();
    if (!_completer.isCompleted) {
      _completer.completeError(err, stackTrace);
    }
  }

  void cancel() {
    if (!isActive) return;
    _isCancelled = true;
    status = RssRefreshStatus.failed;
    finishedAt = DateTime.now();
    error = 'Task cancelled by user';
    if (!_completer.isCompleted) {
      _completer.completeError(Exception('Task cancelled'));
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourceUrl': sourceUrl,
    'status': status.name,
    'force': force,
    'queuedAt': queuedAt.toIso8601String(),
    if (startedAt != null) 'startedAt': startedAt!.toIso8601String(),
    if (finishedAt != null) 'finishedAt': finishedAt!.toIso8601String(),
    if (runDuration != null) 'durationMs': runDuration!.inMilliseconds,
    if (result != null) 'result': result!.toJson(),
    if (error != null) 'error': error,
  };
}

/// Coordinates queued RSS refresh executions.
class RssRefreshManager {
  RssRefreshManager({RssRefreshService? service})
    : _service = service ?? RssRefreshService();

  final RssRefreshService _service;
  final Queue<RssRefreshTask> _queue = Queue<RssRefreshTask>();
  final LinkedHashMap<String, RssRefreshTask> _tasks =
      LinkedHashMap<String, RssRefreshTask>();

  bool _isProcessing = false;
  static const int _maxHistory = 32;

  Future<RssRefreshTask> enqueue(String sourceUrl, {bool force = false}) async {
    final existing = _tasks.values.cast<RssRefreshTask?>().firstWhere(
      (task) => task != null && task.sourceUrl == sourceUrl && task.isActive,
      orElse: () => null,
    );
    if (existing != null) {
      AppLogger.instance.debug(
        '[RssRefreshManager] enqueue: reusing existing task for $sourceUrl (taskId=${existing.id}, status=${existing.status.name})',
      );
      return existing;
    }

    final task = RssRefreshTask(sourceUrl: sourceUrl, force: force);
    _tasks[task.id] = task;
    _queue.add(task);
    AppLogger.instance.debug(
      '[RssRefreshManager] enqueue: created new task for $sourceUrl (taskId=${task.id}, force=$force, queueSize=${_queue.length})',
    );
    _trimHistory();
    _processQueue();
    return task;
  }

  RssRefreshTask? getTask(String taskId) => _tasks[taskId];

  RssRefreshTask? latestForSource(String sourceUrl) {
    return _tasks.values.cast<RssRefreshTask?>().lastWhere(
      (task) => task != null && task.sourceUrl == sourceUrl,
      orElse: () => null,
    );
  }

  List<RssRefreshTask> recentTasks([int limit = 10]) {
    final List<RssRefreshTask> items = _tasks.values.toList(growable: true)
      ..sort((a, b) => b.queuedAt.compareTo(a.queuedAt));
    final int slice = min(limit, items.length);
    return items.sublist(0, slice);
  }

  void _processQueue() {
    if (_isProcessing) {
      AppLogger.instance.debug(
        '[RssRefreshManager] _processQueue: already processing, skipping',
      );
      return;
    }
    _isProcessing = true;
    AppLogger.instance.debug(
      '[RssRefreshManager] _processQueue: started processing (queueSize=${_queue.length})',
    );

    Future<void>(() async {
      while (_queue.isNotEmpty) {
        final task = _queue.removeFirst();
        if (task.isCancelled) continue;
        AppLogger.instance.debug(
          '[RssRefreshManager] _processQueue: processing task ${task.id} for ${task.sourceUrl} (remaining=${_queue.length})',
        );
        task.markRunning();
        try {
          final result = await _service.refreshSource(
            task.sourceUrl,
            force: task.force,
          );
          AppLogger.instance.debug(
            '[RssRefreshManager] _processQueue: task ${task.id} completed successfully',
          );
          task.complete(result);
        } catch (e, stackTrace) {
          AppLogger.instance.error(
            '[RssRefreshManager] _processQueue: task ${task.id} failed: $e',
          );
          AppLogger.instance.error(stackTrace.toString());
          task.fail(e, stackTrace);
        }
      }
      _isProcessing = false;
      AppLogger.instance.debug(
        '[RssRefreshManager] _processQueue: finished processing all tasks',
      );
    });
  }

  void _trimHistory() {
    if (_tasks.length <= _maxHistory) {
      return;
    }
    final keys = _tasks.keys.toList();
    final int removeCount = _tasks.length - _maxHistory;
    for (int i = 0; i < removeCount; i++) {
      _tasks.remove(keys[i]);
    }
  }
}

/// Performs the actual RSS refresh work (network + persistence).
class RssRefreshService {
  RssRefreshService({
    RssRepository? repository,
    DatabaseService? databaseService,
    RssFetchFn? fetcher,
    RssPaginationService? paginationService,
    RssSortUrlResolver? sortUrlResolver,
  }) : _repository =
           repository ??
           RssRepository(databaseService: databaseService ?? DatabaseService()),
       _customFetcher = fetcher,
       _paginationService =
           paginationService ?? RssPaginationService(fetcher: fetcher),
       _sortUrlResolver = sortUrlResolver ?? RssSortUrlResolver.instance;

  final RssRepository _repository;
  final RssFetchFn? _customFetcher;
  late final AdaptiveFetcher _adaptiveFetcher = AdaptiveFetcher.instance;
  final RssPaginationService _paginationService;
  final RssSortUrlResolver _sortUrlResolver;

  static const Duration _rssFetchTimeout = Duration(seconds: 15);

  /// 执行请求（优先使用自定义 fetcher，否则使用 AdaptiveFetcher）
  Future<NetworkStrResponse> _fetch(
    String url, {
    Map<String, String>? headers,
  }) async {
    if (_customFetcher != null) {
      return _customFetcher(url, headers: headers);
    }
    final result = await _adaptiveFetcher.fetch(
      url: url,
      headers: headers,
      timeout: _rssFetchTimeout,
      recordDomainFailures: false,
    );
    return result.response;
  }

  Future<bool> sourceExists(String sourceUrl) {
    return _repository.sourceExists(sourceUrl);
  }

  Future<RssRefreshResult> refreshSource(
    String sourceUrl, {
    bool force = false,
  }) async {
    AppLogger.instance.debug(
      '[RssRefreshService] refreshSource: starting for $sourceUrl (force=$force)',
    );
    final DateTime startTime = DateTime.now();

    AppLogger.instance.debug(
      '[RssRefreshService] refreshSource: fetching source from database',
    );
    final RssSource? source = await _repository.getSourceByUrl(sourceUrl);

    if (source == null) {
      AppLogger.instance.debug(
        '[RssRefreshService] refreshSource: source not found in database: $sourceUrl',
      );
      throw StateError('RSS 源不存在: $sourceUrl');
    }
    AppLogger.instance.debug(
      '[RssRefreshService] refreshSource: source found - ${source.sourceName}',
    );

    // 使用 RssSortUrlResolver 解析 sortUrl（支持 JS 执行和缓存）
    final resolvedEntries = await _sortUrlResolver.resolve(source);
    final List<_SortEntry> sortEntries = resolvedEntries
        .map(
          (e) => _SortEntry(
            name: e.name,
            url: e.url,
            isPaginated: e.isPaginated,
            urlTemplate: e.urlTemplate,
            sourceUrl: source.sourceUrl,
          ),
        )
        .toList();
    AppLogger.instance.debug(
      '[RssRefreshService] refreshSource: resolved ${sortEntries.length} sort entries',
    );

    // 如果没有有效的 URL 可以刷新，抛出明确的错误
    if (sortEntries.isEmpty) {
      final errorMsg =
          'RSS源 "${source.sourceName}" 的 sourceUrl 字段无效（"$sourceUrl"），'
          '且所有 sortUrl 都无法解析。请检查源配置或重新导入。';
      AppLogger.instance.debug('[RssRefreshService] refreshSource: $errorMsg');
      throw StateError(errorMsg);
    }

    for (var i = 0; i < sortEntries.length; i++) {
      AppLogger.instance.debug(
        '[RssRefreshService] refreshSource: sortEntry[$i]: ${sortEntries[i].name} -> ${sortEntries[i].url}',
      );
    }

    final Map<String, RssArticle> existingArticles =
        await _loadExistingArticles(sourceUrl);
    AppLogger.instance.debug(
      '[RssRefreshService] refreshSource: loaded ${existingArticles.length} existing articles',
    );
    final Map<String, RssArticle> upserts = <String, RssArticle>{};

    final Map<String, int> perSortCount = <String, int>{};
    int orderCursor =
        DateTime.now().millisecondsSinceEpoch * 1000 + sortEntries.length * 100;
    var requestSucceeded = false;
    var hasSinglePageFailure = false;
    var hasPaginationFailure = false;

    for (final entry in sortEntries) {
      try {
        List<RssArticle> articles;

        // 检查是否为分页 URL
        if (entry.isPaginated &&
            entry.urlTemplate != null &&
            entry.sourceUrl != null) {
          AppLogger.instance.debug(
            '[RssRefreshService] refreshSource: fetching paginated content for ${entry.name}',
          );

          // 使用分页服务抓取多页内容
          articles = await _paginationService.fetchMultiplePages(
            source: source,
            urlTemplate: entry.urlTemplate!,
            baseUrl: source.sourceUrl,
            sortName: entry.name,
            onPageResult: (succeeded) {
              if (succeeded) {
                requestSucceeded = true;
              } else {
                hasPaginationFailure = true;
              }
            },
          );

          perSortCount[entry.name] = articles.length;
          AppLogger.instance.debug(
            '[RssRefreshService] refreshSource: fetched ${articles.length} articles from pagination',
          );
        } else {
          // 单页抓取（原有逻辑）
          AppLogger.instance.debug(
            '[RssRefreshService] refreshSource: fetching ${entry.name} from ${entry.url}',
          );
          final Map<String, String>? headers = _buildHeaders(source.header);
          final String? requestUrl = await _resolveEntryRequestUrl(
            source,
            entry.url,
          );
          if (requestUrl == null) {
            hasSinglePageFailure = true;
            AppLogger.instance.debug(
              '[RssRefreshService] refreshSource: unresolved URL template for ${entry.name}: ${entry.url}',
            );
            continue;
          }
          final NetworkStrResponse response = await _fetch(
            requestUrl,
            headers: headers,
          );
          AppLogger.instance.debug(
            '[RssRefreshService] refreshSource: received response for ${entry.name} - statusCode=${response.statusCode}',
          );

          if (!response.isSuccess || response.statusCode >= 300) {
            hasSinglePageFailure = true;
            AppLogger.instance.debug(
              '[RssRefreshService] refreshSource: ${response.antiBotError ?? 'HTTP ${response.statusCode}'} for ${entry.url}',
            );
            continue;
          }

          AppLogger.instance.debug(
            '[RssRefreshService] refreshSource: parsing RSS content for ${entry.name}',
          );
          final RssParseResult parseResult = await RssParser.parse(
            source: source,
            sortName: entry.name,
            sortUrl: requestUrl,
            responseUrl: response.url,
            body: response.body ?? '',
          );

          if (parseResult.hasParseFailure) {
            hasSinglePageFailure = true;
            if (parseResult.articles.isEmpty) continue;
          }
          requestSucceeded = true;
          articles = parseResult.articles;
          perSortCount[entry.name] = articles.length;
          AppLogger.instance.debug(
            '[RssRefreshService] refreshSource: parsed ${articles.length} articles from ${entry.name}',
          );
        }

        orderCursor = _mergeArticles(
          source,
          entry.name,
          articles,
          existingArticles,
          upserts,
          orderCursor,
        );
      } catch (e, stackTrace) {
        if (entry.isPaginated) {
          hasPaginationFailure = true;
        } else {
          hasSinglePageFailure = true;
        }
        final reason = _classifyRssRefreshFailure(e);
        AppLogger.instance.error(
          '[RssRefreshService] Failed to refresh ${entry.url}: $e; $reason',
        );
        AppLogger.instance.error(stackTrace.toString());
      }
    }

    if ((hasPaginationFailure || hasSinglePageFailure) && !requestSucceeded) {
      throw StateError('无法刷新订阅源：${source.sourceName}');
    }

    final fetched = upserts.length;
    final (inserted, updated) = _retainChangedArticles(existingArticles, upserts);
    await _repository.commitRefresh(sourceUrl, upserts.values);

    final Duration duration = DateTime.now().difference(startTime);
    final result = RssRefreshResult(
      fetched: fetched,
      inserted: inserted,
      updated: updated,
      perSortCount: perSortCount,
      duration: duration,
      hasPaginationFailure: hasPaginationFailure,
      hasSinglePageFailure: hasSinglePageFailure,
    );
    AppLogger.instance.debug(
      '[RssRefreshService] refreshSource: completed in ${duration.inMilliseconds}ms - fetched=$fetched, inserted=$inserted, updated=$updated',
    );
    return result;
  }

  int _mergeArticles(
    RssSource source,
    String sort,
    List<RssArticle> articles,
    Map<String, RssArticle> existingArticles,
    Map<String, RssArticle> mergedArticles,
    int orderCursor,
  ) {
    for (final article in articles) {
      final link = article.link;
      final existing = mergedArticles[link] ?? existingArticles[link];
      final articleSort = article.sort.isNotEmpty ? article.sort : sort;
      final group = article.group.isNotEmpty
          ? article.group
          : (source.sourceGroup ?? '默认分组');
      mergedArticles[link] = existing == null
          ? article.copyWith(
              origin: source.sourceUrl,
              sort: articleSort,
              group: group,
              order: orderCursor--,
            )
          : existing.copyWith(
              sort: articleSort,
              title: article.title,
              pubDate: article.pubDate,
              description: article.description,
              content: article.content,
              image: article.image,
              group: group,
              variable: article.variable,
            );
    }
    return orderCursor;
  }

  (int, int) _retainChangedArticles(
    Map<String, RssArticle> existingArticles,
    Map<String, RssArticle> mergedArticles,
  ) {
    var inserted = 0;
    var updated = 0;
    mergedArticles.removeWhere((link, article) {
      final existing = existingArticles[link];
      if (existing == null) {
        inserted++;
      } else if (article.sort == existing.sort &&
          article.title == existing.title &&
          article.pubDate == existing.pubDate &&
          article.description == existing.description &&
          article.content == existing.content &&
          article.image == existing.image &&
          article.group == existing.group &&
          article.variable == existing.variable) {
        return true;
      } else {
        updated++;
      }
      return false;
    });
    return (inserted, updated);
  }

  Future<Map<String, RssArticle>> _loadExistingArticles(String origin) async {
    final List<RssArticle> articles = await _repository.getArticlesByOrigin(
      origin,
    );
    final Map<String, RssArticle> map = <String, RssArticle>{};
    for (final article in articles) {
      map[article.link] = article;
    }
    return map;
  }

  Future<String?> _resolveEntryRequestUrl(
    RssSource source,
    String entryUrl,
  ) async {
    String resolved = entryUrl;
    if (entryUrl.contains('{{')) {
      try {
        final engine = RssTemplateEngine();
        await engine.initialize();
        resolved = await engine.resolveTemplateAsync(
          entryUrl,
          source.sourceUrl,
          source,
          page: 1,
        );
      } catch (e) {
        AppLogger.instance.debug(
          '[RssRefreshService] Failed to resolve URL template "$entryUrl": $e',
        );
        return null;
      }
    }

    final trimmed = resolved.trim();
    if (trimmed.isEmpty || trimmed.contains('{{')) {
      return null;
    }
    return _resolveAbsoluteUrl(source.sourceUrl, trimmed);
  }

  String _resolveAbsoluteUrl(String baseUrl, String target) {
    if (target.startsWith('http://') || target.startsWith('https://')) {
      return target;
    }
    try {
      return Uri.parse(baseUrl).resolve(target).toString();
    } catch (_) {
      return target;
    }
  }

  // 注意：旧的 _resolveSortEntries 方法已移除，
  // 现在使用 RssSortUrlResolver.resolve() 替代，支持 JS 执行和缓存

  /// 解析请求头
  /// 支持非标准JSON（单引号、无引号键名等）
  Map<String, String>? _buildHeaders(String? headerRaw) {
    if (headerRaw == null || headerRaw.trim().isEmpty) {
      return null;
    }

    final String trimmed = headerRaw.trim();
    final decoded = LenientJsonDecoder.decode(trimmed);
    if (decoded is Map) {
      return decoded.map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      );
    }

    // Fallback: 按行解析 key: value 格式
    final Map<String, String> headers = <String, String>{};
    final List<String> lines = trimmed.split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final int index = line.indexOf(':');
      if (index <= 0) continue;
      final String key = line.substring(0, index).trim();
      final String value = line.substring(index + 1).trim();
      if (key.isNotEmpty && value.isNotEmpty) {
        headers[key] = value;
      }
    }
    return headers.isEmpty ? null : headers;
  }

  /// 调试模式刷新 RSS 源
  ///
  /// 与 [refreshSource] 类似，但会通过回调实时输出调试日志
  ///
  /// [sourceUrl] RSS 源 URL
  /// [onLog] 日志回调函数，接收日志消息
  /// [force] 是否强制刷新
  ///
  /// 返回刷新结果
  Future<RssRefreshResult> refreshSourceForDebug(
    String sourceUrl, {
    required void Function(String message) onLog,
    bool force = false,
  }) async {
    onLog('开始刷新 RSS 源...');
    final DateTime startTime = DateTime.now();

    onLog('正在从数据库加载源配置...');
    final RssSource? source = await _repository.getSourceByUrl(sourceUrl);

    if (source == null) {
      onLog('❌ RSS 源不存在: $sourceUrl');
      throw StateError('RSS 源不存在: $sourceUrl');
    }
    onLog('✓ 源配置已加载: ${source.sourceName}');

    // 使用 RssSortUrlResolver 解析 sortUrl（支持 JS 执行和缓存）
    onLog('正在解析 sortUrl（可能包含 JS）...');
    final resolvedEntries = await _sortUrlResolver.resolve(source);
    final List<_SortEntry> sortEntries = resolvedEntries
        .map(
          (e) => _SortEntry(
            name: e.name,
            url: e.url,
            isPaginated: e.isPaginated,
            urlTemplate: e.urlTemplate,
            sourceUrl: source.sourceUrl,
          ),
        )
        .toList();
    onLog('解析到 ${sortEntries.length} 个分类 URL');

    if (sortEntries.isEmpty) {
      onLog('❌ 没有有效的 URL 可以刷新');
      throw StateError('RSS源配置无效：没有可刷新的URL');
    }

    for (var i = 0; i < sortEntries.length; i++) {
      onLog('  分类[$i]: ${sortEntries[i].name} -> ${sortEntries[i].url}');
    }

    onLog('正在加载已有文章...');
    final Map<String, RssArticle> existingArticles =
        await _loadExistingArticles(sourceUrl);
    onLog('已有 ${existingArticles.length} 篇文章');

    final Map<String, RssArticle> upserts = <String, RssArticle>{};
    final Map<String, int> perSortCount = <String, int>{};
    int orderCursor =
        DateTime.now().millisecondsSinceEpoch * 1000 + sortEntries.length * 100;
    var hasSinglePageFailure = false;
    var hasPaginationFailure = false;

    for (final entry in sortEntries) {
      onLog('');
      onLog('︾ 开始解析分类: ${entry.name}');
      try {
        List<RssArticle> articles;

        if (entry.isPaginated &&
            entry.urlTemplate != null &&
            entry.sourceUrl != null) {
          onLog('检测到分页 URL，使用分页服务抓取...');

          articles = await _paginationService.fetchMultiplePages(
            source: source,
            urlTemplate: entry.urlTemplate!,
            baseUrl: source.sourceUrl,
            sortName: entry.name,
            onPageResult: (succeeded) {
              if (!succeeded) hasPaginationFailure = true;
            },
          );

          perSortCount[entry.name] = articles.length;
          onLog('分页抓取结束，获取 ${articles.length} 篇文章');
        } else {
          onLog('正在请求: ${entry.url}');
          final Map<String, String>? headers = _buildHeaders(source.header);
          if (headers != null && headers.isNotEmpty) {
            onLog('请求头: ${headers.keys.join(", ")}');
          }

          final String? requestUrl = await _resolveEntryRequestUrl(
            source,
            entry.url,
          );
          if (requestUrl == null) {
            hasSinglePageFailure = true;
            onLog('⚠ URL 模板无法解析，跳过此分类: ${entry.url}');
            continue;
          }

          final NetworkStrResponse response = await _fetch(
            requestUrl,
            headers: headers,
          );
          onLog('HTTP 响应: ${response.statusCode}');

          if (!response.isSuccess || response.statusCode >= 300) {
            hasSinglePageFailure = true;
            onLog('⚠ ${response.antiBotError ?? 'HTTP ${response.statusCode}'}，跳过此分类');
            continue;
          }

          onLog('正在解析 RSS 内容...');
          final contentLength = response.body?.length ?? 0;
          onLog('响应内容长度: $contentLength 字符');

          final RssParseResult parseResult = await RssParser.parse(
            source: source,
            sortName: entry.name,
            sortUrl: requestUrl,
            responseUrl: response.url,
            body: response.body ?? '',
          );

          if (parseResult.hasParseFailure) {
            hasSinglePageFailure = true;
            onLog('❌ 解析失败: ${entry.name}');
            if (parseResult.articles.isEmpty) continue;
          }
          articles = parseResult.articles;
          perSortCount[entry.name] = articles.length;
          onLog('✓ 解析完成，获取 ${articles.length} 篇文章');
        }

        orderCursor = _mergeArticles(
          source,
          entry.name,
          articles,
          existingArticles,
          upserts,
          orderCursor,
        );
        onLog('︽ 分类 ${entry.name} 解析完成');
      } catch (e, stackTrace) {
        if (entry.isPaginated) {
          hasPaginationFailure = true;
        } else {
          hasSinglePageFailure = true;
        }
        onLog('❌ 解析失败: $e');
        AppLogger.instance.error(
          '[RssRefreshService] Debug refresh failed for ${entry.url}: $e',
        );
        AppLogger.instance.error(stackTrace.toString());
      }
    }

    onLog('');
    final fetched = upserts.length;
    final (inserted, updated) = _retainChangedArticles(existingArticles, upserts);
    if (upserts.isNotEmpty) onLog('正在保存 ${upserts.length} 篇文章到数据库...');
    await _repository.commitRefresh(sourceUrl, upserts.values);
    onLog(upserts.isEmpty ? '没有新文章需要保存' : '✓ 文章已保存');

    final Duration duration = DateTime.now().difference(startTime);
    final result = RssRefreshResult(
      fetched: fetched,
      inserted: inserted,
      updated: updated,
      perSortCount: perSortCount,
      duration: duration,
      hasPaginationFailure: hasPaginationFailure,
      hasSinglePageFailure: hasSinglePageFailure,
    );

    onLog('');
    onLog('═══════════════════════════════════════');
    onLog('刷新完成！耗时: ${duration.inMilliseconds}ms');
    onLog('总获取: $fetched, 新增: $inserted, 更新: $updated');
    onLog('═══════════════════════════════════════');

    return result;
  }

  /// 回填历史文章（WordPress 风格 /feed/page/{{page}}/）
  ///
  /// 对于标准 RSS 源（如 https://kexue.fm/feed），尝试通过 WordPress 风格
  /// 的分页 URL（/feed/page/2/, /feed/page/3/ 等）抓取历史文章。
  ///
  /// [sourceUrl] RSS 源 URL
  /// [maxPages] 最大回填页数（默认 3）
  /// [startPage] 起始页码（默认 2，因为第 1 页通常是 sourceUrl 本身）
  /// [onProgress] 进度回调（当前页/总页数/已获取文章数）
  ///
  /// 返回回填结果
  Future<RssRefreshResult> backfillHistory(
    String sourceUrl, {
    int maxPages = 3,
    int startPage = 2,
    void Function(int currentPage, int maxPages, int articleCount)? onProgress,
  }) async {
    AppLogger.instance.debug(
      '[RssRefreshService] backfillHistory: starting for $sourceUrl (startPage=$startPage, maxPages=$maxPages)',
    );
    final DateTime startTime = DateTime.now();

    final RssSource? source = await _repository.getSourceByUrl(sourceUrl);
    if (source == null) {
      throw StateError('RSS 源不存在: $sourceUrl');
    }

    // 构建 WordPress 风格的分页 URL 模板
    // 原始 URL: https://example.com/feed
    // 分页 URL: https://example.com/feed/page/2/
    final baseUrl = source.sourceUrl;
    final wpPaginatedUrlTemplate = _buildWordPressPaginatedUrl(baseUrl);
    if (wpPaginatedUrlTemplate == null) {
      AppLogger.instance.debug(
        '[RssRefreshService] backfillHistory: cannot build paginated URL for $baseUrl',
      );
      throw StateError('无法为此 URL 构建分页模板: $baseUrl');
    }

    AppLogger.instance.debug(
      '[RssRefreshService] backfillHistory: using template $wpPaginatedUrlTemplate',
    );

    final Map<String, RssArticle> existingArticles =
        await _loadExistingArticles(sourceUrl);
    final Map<String, RssArticle> upserts = <String, RssArticle>{};

    int fetched = 0;
    int inserted = 0;
    int updated = 0;

    final int baseOrder = DateTime.now().millisecondsSinceEpoch * 1000;
    int orderCursor = baseOrder;

    final int endPage = startPage + maxPages - 1;
    int consecutiveEmptyPages = 0;
    const int maxEmptyPages = 2;

    for (int page = startPage; page <= endPage; page++) {
      onProgress?.call(page - startPage + 1, maxPages, fetched);

      // 构建当前页 URL
      final pageUrl = wpPaginatedUrlTemplate.replaceAll(
        '{{page}}',
        page.toString(),
      );
      AppLogger.instance.debug(
        '[RssRefreshService] backfillHistory: fetching page $page from $pageUrl',
      );

      try {
        final Map<String, String>? headers = _buildHeaders(source.header);
        final NetworkStrResponse response = await _fetch(
          pageUrl,
          headers: headers,
        );

        if (!response.isSuccess || response.statusCode >= 300) {
          AppLogger.instance.debug(
            '[RssRefreshService] backfillHistory: ${response.antiBotError ?? 'HTTP ${response.statusCode}'} for page $page, stopping',
          );
          break;
        }

        final RssParseResult parseResult = await RssParser.parse(
          source: source,
          sortName: '历史回填',
          sortUrl: pageUrl,
          responseUrl: response.url,
          body: response.body ?? '',
        );

        final articles = parseResult.articles;
        if (articles.isEmpty) {
          consecutiveEmptyPages++;
          AppLogger.instance.debug(
            '[RssRefreshService] backfillHistory: page $page is empty (consecutiveEmptyPages=$consecutiveEmptyPages)',
          );
          if (consecutiveEmptyPages >= maxEmptyPages) {
            AppLogger.instance.debug(
              '[RssRefreshService] backfillHistory: too many empty pages, stopping',
            );
            break;
          }
          continue;
        }

        consecutiveEmptyPages = 0;
        fetched += articles.length;

        // 处理文章
        for (final RssArticle raw in articles) {
          final String link = raw.link;
          final String group = raw.group.isNotEmpty
              ? raw.group
              : (source.sourceGroup ?? '默认分组');
          final RssArticle normalized = raw.copyWith(
            origin: source.sourceUrl,
            sort: raw.sort.isNotEmpty ? raw.sort : '历史回填',
            group: group,
          );

          final RssArticle? existing = existingArticles[link];
          if (existing == null) {
            inserted++;
            upserts[link] = normalized.copyWith(order: orderCursor--);
          } else {
            updated++;
            upserts[link] = existing.copyWith(
              sort: normalized.sort,
              title: normalized.title,
              pubDate: normalized.pubDate ?? existing.pubDate,
              description: normalized.description ?? existing.description,
              content: normalized.content ?? existing.content,
              image: normalized.image ?? existing.image,
              group: normalized.group,
              variable: normalized.variable ?? existing.variable,
            );
          }

          existingArticles[link] = upserts[link]!;
        }

        AppLogger.instance.debug(
          '[RssRefreshService] backfillHistory: page $page fetched ${articles.length} articles',
        );

        // 页间延迟
        if (page < endPage) {
          await Future.delayed(const Duration(milliseconds: 500));
        }
      } catch (e, stackTrace) {
        AppLogger.instance.error(
          '[RssRefreshService] backfillHistory: failed to fetch page $page: $e',
        );
        AppLogger.instance.error(stackTrace.toString());
        break;
      }
    }

    if (upserts.isNotEmpty) {
      AppLogger.instance.debug(
        '[RssRefreshService] backfillHistory: saving ${upserts.length} articles to database',
      );
      await _repository.commitRefresh(sourceUrl, upserts.values, updateTimestamp: false);
    }

    final Duration duration = DateTime.now().difference(startTime);
    final result = RssRefreshResult(
      fetched: fetched,
      inserted: inserted,
      updated: updated,
      perSortCount: {'历史回填': fetched},
      duration: duration,
    );

    AppLogger.instance.debug(
      '[RssRefreshService] backfillHistory: completed in ${duration.inMilliseconds}ms - fetched=$fetched, inserted=$inserted, updated=$updated',
    );

    return result;
  }

  /// 构建 WordPress 风格的分页 URL 模板
  ///
  /// 输入: https://example.com/feed 或 https://example.com/feed/
  /// 输出: https://example.com/feed/page/{{page}}/
  String? _buildWordPressPaginatedUrl(String baseUrl) {
    try {
      final uri = Uri.parse(baseUrl);
      if (uri.scheme.isEmpty || uri.host.isEmpty) {
        return null;
      }

      // 移除尾部斜杠
      String path = uri.path;
      if (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }

      // 构建分页路径
      final paginatedPath = '$path/page/{{page}}/';

      return uri.replace(path: paginatedPath).toString();
    } catch (e) {
      return null;
    }
  }

  @visibleForTesting
  static String classifyRssRefreshFailureForTesting(Object error) {
    return _classifyRssRefreshFailure(error);
  }

  static String _classifyRssRefreshFailure(Object error) {
    final text = error.toString();
    if (_isAntiBotFailureText(text)) {
      return '站点反爬验证未通过，请在源登录/浏览器中完成验证后重试';
    }
    if (_isTransportFailureText(text)) {
      return '网络连接或 TLS/重定向失败，请检查源站可达性或代理设置';
    }
    return '刷新失败，请检查源规则或网络';
  }

  static bool _isAntiBotFailureText(String text) {
    return text.contains('cloudflareChallenge') ||
        text.contains('probePage') ||
        text.contains('反爬验证') ||
        text.contains('cf_clearance') ||
        text.contains('Turnstile') ||
        text.contains('hCaptcha') ||
        text.contains('reCAPTCHA');
  }

  static bool _isTransportFailureText(String text) {
    return text.contains('Redirect limit exceeded') ||
        text.contains('HandshakeException') ||
        text.contains('Connection terminated during handshake') ||
        text.contains('connectionTimeout') ||
        text.contains('NSURLErrorDomain');
  }
}

class _SortEntry {
  _SortEntry({
    required this.name,
    required this.url,
    this.isPaginated = false,
    this.urlTemplate,
    this.sourceUrl,
  });
  final String name;
  final String url;

  /// 是否为分页 URL（包含 {{page}} 模板）
  final bool isPaginated;

  /// 原始 URL 模板（仅在 isPaginated=true 时有值）
  final String? urlTemplate;

  /// RSS 源 URL（用于分页服务的变量管理）
  final String? sourceUrl;
}
