import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:collection';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_book_result.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/utils/chapter_body_issue.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:legado_ios/utils/string_similarity.dart';
import 'package:legado_ios/utils/trial_book_url.dart';

export 'package:legado_ios/utils/chapter_position.dart' show ChapterMatch;

typedef ChapterAlignment = ({
  Book oldBook,
  String? oldTitle,
  String? previousOldTitle,
  String? nextOldTitle,
  List<BookChapter> chapters,
  int suggestedIndex,
  ChapterMatch match,
});

/// 书源切换状态管理
class ChangeSourceProvider extends ChangeNotifier {
  static const int _e2eMaxChangeSourceSources = int.fromEnvironment(
    'LEGADO_E2E_CHANGE_SOURCE_MAX_SOURCES',
    defaultValue: 0,
  );

  final BookRepository _bookRepository;
  final BookSourceRepository _bookSourceRepository;
  final ChapterRepository _chapterRepository;
  final ChapterCacheRepository _chapterCacheRepository;
  final BookSourceService _bookSourceService;
  final SourceSettings Function()? _getSourceSettings;

  // 当前书籍
  Book? _currentBook;
  Book? get currentBook => _currentBook;

  // 面板打开时的书架状态。确认时在阅读器写入进度后再取事务快照。
  Book? _bookshelfSnapshot;

  // 搜索结果列表
  List<SearchBookResult> _searchResults = [];
  List<SearchBookResult> get searchResults => List.unmodifiable(_searchResults);

  // 是否正在搜索
  bool _isSearching = false;
  bool get isSearching => _isSearching;

  // 搜索进度（已完成数量/总数量）
  int _searchProgress = 0;
  int _totalSources = 0;
  int get searchProgress => _searchProgress;
  int get totalSources => _totalSources;
  String _currentSearchingSource = '';
  String get currentSearchingSource => _currentSearchingSource;

  // 流式并行搜索状态（对齐 Legado Android 和搜索模块）
  // 已派发但未完成的书源在取消时仍可续搜。筛选只改变调度，不丢弃其他候选。
  final _remainingSources = <BookSource>{};
  final _activeSources = <BookSource>{};
  final _searchQueue = Queue<BookSource>();
  String _sourceQuery = '';
  bool get hasMoreSources => _searchQueue.isNotEmpty;

  // 命中书源批次控制（每批达到指定新增命中书源数量后暂停）
  int _resultBatchSize = 20; // 每批加载的命中书源数量
  int _batchHits = 0;
  // 暂停只结束本批调度；在途请求仍属于同一会话，占用续搜并发名额。
  int _activeWorkers = 0;
  Completer<void>? _batchDone;

  void _finishBatch() {
    _batchDone?.complete();
    _batchDone = null;
  }

  void _invalidateSearch() {
    _searchGeneration++;
    _isSearching = false;
    _activeWorkers = 0;
    _activeSources.clear();
    _finishBatch();
    for (final token in _activeRequests) {
      if (!token.isCancelled) token.cancel('change-source session ended');
    }
    _activeRequests.clear();
    _chapterLoadTasks.clear();
    _tocLoadQueue.clear();
    _tocPendingKeys.clear();
    _tocActiveCount = 0;
  }

  // 排序方式
  SourceSortType _sortType = SourceSortType.similarity;
  SourceSortType get sortType => _sortType;

  // 筛选条件
  bool _hideSameSource = false;
  bool get hideSameSource => _hideSameSource;

  bool _onlyShowValid = false;
  bool get onlyShowValid => _onlyShowValid;

  // 错误信息
  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // 只在用户明确选择切换到该书源时交给 UI 触发登录流程。
  NeedsLoginException? _needsLoginException;
  NeedsLoginException? get needsLoginException => _needsLoginException;

  void clearNeedsLoginException() {
    _needsLoginException = null;
    notifyListeners();
  }

  // 列表只需数量。完整目录仅保留近期几份，超长单本仍可直接用于核对。
  static const _maxCachedTocs = 4;
  static const _maxCachedChapters = 12000;
  final Map<String, List<BookChapter>> _chapterCache = {};
  // 目录缓存对应的已解析书籍信息（含真实 tocUrl 等）
  final Map<String, Book> _resolvedBookCache = {};
  // 目录加载中的任务复用（避免同一书重复并发加载）
  final Map<String, Future<List<BookChapter>?>> _chapterLoadTasks = {};

  // 增量去重映射（避免每次遍历全量结果）
  final Map<String, SearchBookResult> _dedupMap = {};

  // 目录加载队列（用于补全章节数量/可用性）
  static const int _maxTocConcurrentLoads = 2;
  final _tocLoadQueue = Queue<_TocLoadRequest>();
  final Set<String> _tocPendingKeys = {};
  int _tocActiveCount = 0;

  // 服务层超时会取消传入的令牌，不能让一个慢源取消整个会话。
  final Set<CancelToken> _activeRequests = {};
  String? _currentSessionKey;

  bool _disposed = false;

  // Invalidates late completions from cancelled searches before they mutate UI state.
  int _searchGeneration = 0;

  ChangeSourceProvider({
    required BookRepository bookRepository,
    required BookSourceRepository bookSourceRepository,
    required ChapterRepository chapterRepository,
    required ChapterCacheRepository chapterCacheRepository,
    required BookSourceService bookSourceService,
    SourceSettings Function()? getSourceSettings,
  }) : _bookRepository = bookRepository,
       _bookSourceRepository = bookSourceRepository,
       _chapterRepository = chapterRepository,
       _chapterCacheRepository = chapterCacheRepository,
       _bookSourceService = bookSourceService,
       _getSourceSettings = getSourceSettings;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  /// 初始化（设置当前书籍）
  Future<bool> initWithBook(Book book) async {
    _errorMessage = null;
    _needsLoginException = null;
    _invalidateSearch();
    _currentSearchingSource = '';
    _sourceQuery = '';
    final generation = _searchGeneration;

    // 优先从数据库重新加载，避免路由传入对象非最新
    final stored = await _bookRepository.getBookByUrl(book.bookUrl);
    if (!_isCurrentSearch(generation)) return false;
    final dbBook = stored?.origin == book.origin ? stored : null;
    _bookshelfSnapshot = dbBook;
    final latestBook = dbBook ?? book;

    // 只补全页面展示，打开或取消换源不会修改书架记录。
    if (latestBook.totalChapterNum <= 0) {
      final chapterCount = await _chapterRepository.getChapterCount(
        latestBook.bookUrl,
      );
      if (!_isCurrentSearch(generation)) return false;
      if (chapterCount > 0) {
        final updated = latestBook.copyWith(totalChapterNum: chapterCount);
        _currentBook = updated;
      } else {
        _currentBook = latestBook;
      }
    } else {
      _currentBook = latestBook;
    }

    final sessionKey = _buildSessionKey(_currentBook!);
    // Provider 跨页面存活，只续用最近一本书，不为每本书复制书源和完整目录。
    if (_currentSessionKey == sessionKey && _searchResults.isNotEmpty) {
      _rebuildSearchQueue();
      final timeout = Duration(
        seconds: math.max(
          15,
          _getSourceSettings?.call().changeSourceTimeout ?? 60,
        ),
      );
      for (final result in _searchResults) {
        _scheduleTocLoadIfNeeded(result, timeout: timeout);
      }
      notifyListeners();
      return true;
    }

    _currentSessionKey = sessionKey;
    _resetSearchState();
    notifyListeners();
    return false;
  }

  /// 开始搜索同名书籍（流式并行版，对齐 Legado Android 和搜索模块）
  ///
  /// 并发模型：保持 N 个并发请求持续运行，一个完成立即发起下一个
  Future<void> searchBook({String? group, bool forceRefresh = false}) async {
    if (_currentBook == null) {
      _errorMessage = '未设置当前书籍';
      notifyListeners();
      return;
    }

    if (_isSearching) {
      AppLogger.instance.debug('Already searching...');
      return;
    }

    if (!forceRefresh && group == null && _searchResults.isNotEmpty) return;

    _resetSearchState();
    final searchGeneration = _searchGeneration;
    _isSearching = true;
    _errorMessage = null;
    _needsLoginException = null;
    notifyListeners();

    try {
      // 获取启用的书源
      List<BookSource> sources;
      if (group != null && group.isNotEmpty) {
        sources = await _bookSourceService.getEnabledSourcesByGroup(group);
      } else {
        sources = await _bookSourceService.getEnabledSources();
      }
      if (!_isCurrentSearch(searchGeneration)) return;
      if (_e2eMaxChangeSourceSources > 0 &&
          sources.length > _e2eMaxChangeSourceSources) {
        sources = sources.take(_e2eMaxChangeSourceSources).toList();
      }

      if (sources.isEmpty) {
        _errorMessage = '没有可用的书源';
        _isSearching = false;
        notifyListeners();
        return;
      }

      _remainingSources.addAll(sources);
      _totalSources = _remainingSources.length;
      _rebuildSearchQueue();
      final settings = _getSourceSettings?.call();
      final timeout = Duration(
        seconds: math.max(5, settings?.changeSourceTimeout ?? 60),
      );

      // 实际并发数 = min(threadCount, maxConcurrent)，对齐 Android
      final actualConcurrent = math.min(
        settings?.searchBatchSize ?? 16,
        settings?.maxSearchConcurrent ?? 9,
      );

      // 读取每批有效结果数量配置
      _resultBatchSize = settings?.searchResultBatchSize ?? 20;
      if (_resultBatchSize < 1) {
        _resultBatchSize = 1;
      }

      AppLogger.instance.debug(
        'Starting change-source search with $_totalSources sources, concurrency: $actualConcurrent, result batch: $_resultBatchSize',
      );

      await _searchParallel(
        concurrency: actualConcurrent,
        timeout: timeout,
        searchGeneration: searchGeneration,
      );

      AppLogger.instance.debug(
        'Change-source search completed: ${_searchResults.length} results',
      );
    } catch (e) {
      if (_isCurrentSearch(searchGeneration)) {
        _errorMessage = '搜索失败: $e';
        AppLogger.instance.debug('Search error: $e');
      }
    } finally {
      if (_isCurrentSearch(searchGeneration)) {
        _isSearching = false;
        _currentSearchingSource = '';
        notifyListeners();
      }
    }
  }

  /// 停止搜索
  void stopSearch() {
    final hadActiveWork =
        _isSearching ||
        _activeRequests.isNotEmpty ||
        _tocPendingKeys.isNotEmpty;

    _invalidateSearch();
    _currentSearchingSource = '';

    if (hadActiveWork) {
      _rebuildSearchQueue();
      notifyListeners();
    }
  }

  /// 设置排序方式
  void setSortType(SourceSortType type) {
    if (_sortType != type) {
      _sortType = type;
      _sortResults();
      notifyListeners();
    }
  }

  /// 设置筛选条件
  void setHideSameSource(bool hide) {
    if (_hideSameSource != hide) {
      _hideSameSource = hide;
      notifyListeners();
    }
  }

  void setOnlyShowValid(bool onlyValid) {
    if (_onlyShowValid != onlyValid) {
      _onlyShowValid = onlyValid;
      notifyListeners();
    }
  }

  bool _matchesQuery(BookSource source) =>
      _sourceQuery.isEmpty ||
      source.bookSourceName.toLowerCase().contains(_sourceQuery) ||
      source.bookSourceUrl.toLowerCase().contains(_sourceQuery);

  void _rebuildSearchQueue() {
    _batchHits = 0;
    _searchQueue.clear();
    for (final source in _remainingSources) {
      if (!_activeSources.contains(source) && _matchesQuery(source)) {
        _searchQueue.add(source);
      }
    }
  }

  void setSourceQuery(String value) {
    final query = value.trim().toLowerCase();
    if (query == _sourceQuery) return;
    _sourceQuery = query;
    _rebuildSearchQueue();
    if (query.isEmpty) {
      _finishBatch();
    } else if (!_isSearching && hasMoreSources) {
      unawaited(loadMoreSources());
      return;
    }
    notifyListeners();
  }

  /// 加载下一批书源搜索结果（流式并行版）
  Future<void> loadMoreSources({String? group}) async {
    if (_isSearching || !hasMoreSources || _currentBook == null) {
      return;
    }

    _isSearching = true;
    _errorMessage = null;
    notifyListeners();

    _batchHits = 0;
    final searchGeneration = _searchGeneration;

    try {
      // 读取设置中的并发配置
      final settings = _getSourceSettings?.call();
      final actualConcurrent = math.min(
        settings?.searchBatchSize ?? 16,
        settings?.maxSearchConcurrent ?? 9,
      );
      final timeout = Duration(
        seconds: math.max(5, settings?.changeSourceTimeout ?? 60),
      );

      await _searchParallel(
        concurrency: actualConcurrent,
        timeout: timeout,
        searchGeneration: searchGeneration,
      );

      AppLogger.instance.debug(
        'Change-source loadMore completed: ${_searchResults.length} results',
      );
    } catch (e) {
      if (_isCurrentSearch(searchGeneration)) {
        _errorMessage = '加载更多书源失败: $e';
        AppLogger.instance.debug('Change-source loadMore error: $e');
      }
    } finally {
      if (_isCurrentSearch(searchGeneration)) {
        _isSearching = false;
        _currentSearchingSource = '';
        notifyListeners();
      }
    }
  }

  /// 排序结果
  void _sortResults() {
    switch (_sortType) {
      case SourceSortType.similarity:
        _searchResults.sort((a, b) => b.similarity.compareTo(a.similarity));
        break;
      case SourceSortType.latestChapter:
        _searchResults.sort((a, b) {
          // 优先按是否有最新章节排序
          if (a.latestChapterTitle != null && b.latestChapterTitle == null) {
            return -1;
          }
          if (a.latestChapterTitle == null && b.latestChapterTitle != null) {
            return 1;
          }
          // 然后按相似度
          return b.similarity.compareTo(a.similarity);
        });
        break;
      case SourceSortType.chapterCount:
        _searchResults.sort((a, b) {
          final countCompare = b.chapterCount.compareTo(a.chapterCount);
          if (countCompare != 0) return countCompare;
          return b.similarity.compareTo(a.similarity);
        });
        break;
      case SourceSortType.sourceWeight:
        _searchResults.sort((a, b) {
          final weightCompare = b.sourceScore.compareTo(a.sourceScore);
          if (weightCompare != 0) return weightCompare;
          return b.similarity.compareTo(a.similarity);
        });
        break;
    }
  }

  /// 流式并行搜索核心实现（对齐 Android flatMapMerge）
  ///
  /// 保持 [concurrency] 个并发请求持续运行，一个完成立即发起下一个
  /// 每个书源完成后立即通知 UI 更新
  Future<void> _searchParallel({
    required int concurrency,
    required Duration timeout,
    required int searchGeneration,
  }) async {
    if (!hasMoreSources || _currentBook == null) return;

    final bookName = _currentBook!.name;
    final bookAuthor = _currentBook!.author;

    bool isCurrentSearch() => _isCurrentSearch(searchGeneration);
    // 搜索单个书源
    Future<void> searchSource(BookSource source) async {
      if (!isCurrentSearch()) return;
      _currentSearchingSource = source.bookSourceName;
      final cancelToken = CancelToken();
      _activeRequests.add(cancelToken);
      try {
        // 使用 BookSourceService 搜索书籍
        final searchBooks = await _bookSourceService
            .searchBook(
              source,
              bookName,
              author: bookAuthor,
              timeout: timeout,
              cancelToken: cancelToken,
            )
            .timeout(
              timeout,
              onTimeout: () {
                if (!cancelToken.isCancelled) {
                  cancelToken.cancel('search timeout');
                }
                AppLogger.instance.debug('书源 ${source.bookSourceName} 换源搜索超时');
                return <SearchBook>[];
              },
            );

        if (!isCurrentSearch() || cancelToken.isCancelled) return;

        final tocTimeout = Duration(seconds: math.max(timeout.inSeconds, 15));
        var hit = false;
        for (final searchBook in searchBooks) {
          final similarity = StringSimilarity.calculateBookSimilarity(
            bookName,
            bookAuthor,
            searchBook.name,
            searchBook.author,
          );

          if (similarity < 0.7) continue;
          final key = '${searchBook.origin}@${searchBook.bookUrl}';
          final previous = _dedupMap[key];
          if (previous != null && previous.similarity >= similarity) continue;
          final current = _currentBook!;
          final count =
              previous?.chapterCount ??
              (searchBook.origin == current.origin &&
                      searchBook.bookUrl == current.bookUrl
                  ? current.totalChapterNum
                  : 0);
          final result = SearchBookResult.fromSearchBook(
            searchBook,
            similarity: similarity,
            sourceScore: source.weight,
            chapterCount: count,
            tocLoaded: count > 0,
          );
          _dedupMap[key] = result;
          hit = true;
          _scheduleTocLoadIfNeeded(result, timeout: tocTimeout);
        }
        if (hit) {
          if (_matchesQuery(source)) _batchHits++;
          _searchResults = _dedupMap.values.toList();
          _sortResults();
        }

        AppLogger.instance.debug(
          '书源 ${source.bookSourceName} 返回 ${searchBooks.length} 个结果',
        );
      } catch (e) {
        if (e is DioException && e.type == DioExceptionType.cancel) {
          AppLogger.instance.debug('书源 ${source.bookSourceName} 换源搜索被取消');
        } else {
          AppLogger.instance.debug('书源 ${source.bookSourceName} 换源搜索失败: $e');
        }
      } finally {
        _activeRequests.remove(cancelToken);
        if (isCurrentSearch()) {
          _activeSources.remove(source);
          _remainingSources.remove(source);
          _searchProgress++;
          notifyListeners();
        }
      }
    }

    final done = _batchDone = Completer<void>();
    Future<void> worker() async {
      _activeWorkers++;
      try {
        while (isCurrentSearch() && _batchDone != null && hasMoreSources) {
          final source = _searchQueue.removeFirst();
          _activeSources.add(source);
          await searchSource(source);
          if (!isCurrentSearch()) return;
          if (hasMoreSources && _batchHits >= _resultBatchSize) {
            _finishBatch();
          }
        }
      } finally {
        if (isCurrentSearch()) {
          _activeWorkers--;
          if (_activeWorkers == 0) _finishBatch();
        }
      }
    }

    final available = math.max(1, concurrency) - _activeWorkers;
    final workerCount = math.min(available, _searchQueue.length);
    for (var i = 0; i < workerCount; i++) {
      unawaited(worker());
    }
    if (_activeWorkers == 0) _finishBatch();
    await done.future;
  }

  void retryToc(SearchBookResult result) {
    _scheduleTocLoadIfNeeded(
      result,
      timeout: Duration(
        seconds: math.max(
          15,
          _getSourceSettings?.call().changeSourceTimeout ?? 60,
        ),
      ),
      priority: true,
    );
    notifyListeners();
  }

  void _scheduleTocLoadIfNeeded(
    SearchBookResult result, {
    required Duration timeout,
    bool priority = false,
  }) {
    final key = '${result.origin}@${result.bookUrl}';
    if (result.tocLoaded) return;
    if (_tocPendingKeys.contains(key)) return;
    _tocPendingKeys.add(key);
    final request = _TocLoadRequest(key: key, result: result, timeout: timeout);
    if (priority ||
        (_sourceQuery.isNotEmpty &&
            (result.originName.toLowerCase().contains(_sourceQuery) ||
                result.origin.toLowerCase().contains(_sourceQuery)))) {
      _tocLoadQueue.addFirst(request);
    } else {
      _tocLoadQueue.addLast(request);
    }
    _drainTocLoadQueue();
  }

  void _drainTocLoadQueue() {
    while (_tocActiveCount < _maxTocConcurrentLoads &&
        _tocLoadQueue.isNotEmpty) {
      final req = _tocLoadQueue.removeFirst();
      final token = CancelToken();
      _activeRequests.add(token);
      _tocActiveCount++;
      unawaited(_loadTocForResult(req, token));
    }
  }

  Future<void> _loadTocForResult(_TocLoadRequest req, CancelToken token) async {
    List<BookChapter>? chapters;
    try {
      chapters = await getChapterList(
        req.result,
        timeout: req.timeout,
        cancelToken: token,
      );
    } on NeedsLoginException {
      // 用户确认换源时再提示登录。
      return;
    } finally {
      if (_activeRequests.remove(token)) {
        _tocActiveCount--;
        _tocPendingKeys.remove(req.key);
        _drainTocLoadQueue();
        if (chapters == null || chapters.isEmpty) notifyListeners();
      }
    }
  }

  void _cacheToc(String key, Book book, List<BookChapter> chapters) {
    _chapterCache[key] = chapters;
    _resolvedBookCache[key] = book;
    var count = _chapterCache.values.fold<int>(0, (n, toc) => n + toc.length);
    while (_chapterCache.length > 1 &&
        (_chapterCache.length > _maxCachedTocs || count > _maxCachedChapters)) {
      final oldest = _chapterCache.keys.first;
      count -= _chapterCache.remove(oldest)!.length;
      _resolvedBookCache.remove(oldest);
    }
    final result = _dedupMap[key];
    if (result == null || result.chapterCount == chapters.length) return;
    final updated = result.copyWith(
      chapterCount: chapters.length,
      tocLoaded: true,
    );
    _dedupMap[key] = updated;
    _searchResults[_searchResults.indexOf(result)] = updated;
    if (_sortType == SourceSortType.chapterCount) _sortResults();
    notifyListeners();
  }

  /// 获取书籍章节列表（带缓存）
  Future<List<BookChapter>?> getChapterList(
    SearchBookResult result, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
    bool tryLoadBookInfoIfNeeded = true,
  }) async {
    final cacheKey = '${result.origin}@${result.bookUrl}';

    // 检查缓存
    if (_chapterCache.containsKey(cacheKey)) {
      return _chapterCache[cacheKey];
    }

    // 复用进行中的同 key 目录请求，避免重复加载
    final inFlightTask = _chapterLoadTasks[cacheKey];
    if (inFlightTask != null) {
      return await inFlightTask;
    }

    final task = _loadAndCacheChapterList(
      result,
      cacheKey,
      timeout: timeout,
      cancelToken: cancelToken,
      tryLoadBookInfoIfNeeded: tryLoadBookInfoIfNeeded,
    );
    _chapterLoadTasks[cacheKey] = task;

    try {
      return await task;
    } finally {
      if (identical(_chapterLoadTasks[cacheKey], task)) {
        _chapterLoadTasks.remove(cacheKey);
      }
    }
  }

  Future<List<BookChapter>?> _loadAndCacheChapterList(
    SearchBookResult result,
    String cacheKey, {
    required Duration timeout,
    CancelToken? cancelToken,
    required bool tryLoadBookInfoIfNeeded,
  }) async {
    final generation = _searchGeneration;
    try {
      final source = await _bookSourceRepository.getBookSourceByUrl(
        result.origin,
      );
      if (cancelToken?.isCancelled == true) return null;
      if (source == null) {
        AppLogger.instance.debug('Book source not found: ${result.origin}');
        return null;
      }

      var tempBook = Book(
        bookUrl: result.bookUrl,
        tocUrl: result.tocUrl ?? '',
        origin: result.origin,
        originName: result.originName,
        name: result.name,
        author: result.author,
        type: result.type,
        variable: result.searchBook.variable,
      );

      Future<void> resolveInfo() async {
        Book? info;
        try {
          info = await _bookSourceService.getBookInfo(
            source,
            tempBook.bookUrl,
            timeout: timeout,
            cancelToken: cancelToken,
          );
        } on BookSourceParseException {
          // 详情字段解析失败不代表同页的目录规则也不可用。
          return;
        }
        if (info != null) {
          tempBook = tempBook.copyWith(
            tocUrl: info.tocUrl.isNotEmpty ? info.tocUrl : tempBook.tocUrl,
            variable: info.variable ?? tempBook.variable,
            coverUrl: info.coverUrl ?? tempBook.coverUrl,
            intro: info.intro ?? tempBook.intro,
            kind: info.kind ?? tempBook.kind,
            latestChapterTitle:
                info.latestChapterTitle ?? tempBook.latestChapterTitle,
            latestChapterTime: info.latestChapterTime,
          );
        }
      }

      final hasTocRule = source.ruleBookInfo?.tocUrl?.trim().isNotEmpty == true;
      final needsInfo =
          tryLoadBookInfoIfNeeded &&
          source.ruleBookInfo != null &&
          (tempBook.tocUrl.isEmpty ||
              (tempBook.tocUrl == tempBook.bookUrl && hasTocRule));
      if (needsInfo) await resolveInfo();
      bool cancelled() =>
          cancelToken?.isCancelled == true || !_isCurrentSearch(generation);
      if (cancelled()) return null;
      Future<List<BookChapter>> readToc() => _bookSourceService.getChapterList(
        source,
        tempBook,
        timeout: timeout,
        cancelToken: cancelToken,
      );
      List<BookChapter> chapters;
      try {
        chapters = await readToc();
      } on BookSourceParseException {
        chapters = const [];
      }
      if (cancelled()) return null;
      // 搜索结果自带的目录地址可能已失效；仅当详情给出不同地址或变量时重试。
      if (chapters.isEmpty &&
          tryLoadBookInfoIfNeeded &&
          !needsInfo &&
          hasTocRule) {
        final previous = tempBook;
        await resolveInfo();
        if (cancelled()) return null;
        if (previous.tocUrl != tempBook.tocUrl ||
            previous.variable != tempBook.variable) {
          chapters = await readToc();
        }
      }
      if (cancelled() || chapters.isEmpty) return null;
      _cacheToc(cacheKey, tempBook, chapters);

      return chapters;
    } on NeedsLoginException {
      // 后台补全目录时只保留“尚未验证”的结果，不弹登录提示。
      // 用户明确选择该书源切换时会重新加载目录并提示登录。
      rethrow;
    } catch (e) {
      AppLogger.instance.debug('Error getting chapter list: $e');
      return null;
    }
  }

  Book _mergeBookMetaFromCache(Book baseBook, String cacheKey) {
    final resolved = _resolvedBookCache[cacheKey];
    if (resolved == null) return baseBook;
    return baseBook.copyWith(
      tocUrl: resolved.tocUrl.isNotEmpty ? resolved.tocUrl : baseBook.tocUrl,
      coverUrl: resolved.coverUrl ?? baseBook.coverUrl,
      intro: resolved.intro ?? baseBook.intro,
      kind: resolved.kind ?? baseBook.kind,
      latestChapterTitle:
          resolved.latestChapterTitle ?? baseBook.latestChapterTitle,
      latestChapterTime: resolved.latestChapterTime > 0
          ? resolved.latestChapterTime
          : baseBook.latestChapterTime,
      variable: resolved.variable ?? baseBook.variable,
    );
  }

  // A reader flush is expected when confirming a source change. The other
  // shelf fields must still match the book shown when the panel opened.
  static Map<String, dynamic> _shelfFieldsWithoutProgress(Book book) =>
      book.toJson()
        ..remove('dur_chapter_index')
        ..remove('dur_chapter_pos')
        ..remove('dur_chapter_time')
        ..remove('dur_chapter_title');

  /// 执行书源切换
  Future<Book?> changeSource(
    SearchBookResult newSource, {
    Book? readerBook,
    bool? reverseToc,
    Future<int?> Function(ChapterAlignment alignment)? reviewAlignment,
    Future<void> Function(Book, List<BookChapter>, String)? onPrepareReader,
    VoidCallback? onCommitStarted,
    bool Function()? canCommit,
  }) async {
    _needsLoginException = null;
    _errorMessage = null;
    if (_currentBook == null) {
      _errorMessage = '未设置当前书籍';
      return null;
    }

    try {
      AppLogger.instance.debug(
        'Changing source from ${_currentBook!.originName} to ${newSource.originName}',
      );

      final current = _currentBook!;
      final openedShelf = _bookshelfSnapshot;
      if (readerBook != null &&
          (readerBook.origin != current.origin ||
              readerBook.bookUrl != current.bookUrl)) {
        _errorMessage = '当前书籍已改变，请重新换源';
        return null;
      }
      // The panel awaits beforeSourceChange (including the progress write)
      // before calling us. Read that new row, but don't silently accept
      // unrelated edits, a different source, or removal from the shelf.
      final bookshelfSnapshot = openedShelf == null
          ? null
          : await _bookRepository.getBookByUrl(current.bookUrl);
      if (_disposed ||
          !identical(_currentBook, current) ||
          canCommit?.call() == false) {
        return null;
      }
      if (openedShelf != null &&
          (bookshelfSnapshot == null ||
              !mapEquals(
                _shelfFieldsWithoutProgress(openedShelf),
                _shelfFieldsWithoutProgress(bookshelfSnapshot),
              ))) {
        _errorMessage = '原书籍已更新，请关闭换源面板后重试';
        return null;
      }
      final sourceBook = bookshelfSnapshot ?? current;
      final oldBook = readerBook != null && bookshelfSnapshot == null
          ? sourceBook.copyWith(
              durChapterIndex: readerBook.durChapterIndex,
              durChapterPos: readerBook.durChapterPos,
              durChapterTime: readerBook.durChapterTime,
              durChapterTitle: readerBook.durChapterTitle,
            )
          : sourceBook;
      if (oldBook.origin == 'local') {
        _errorMessage = '本地书籍不支持换源';
        return null;
      }

      final source = await _bookSourceRepository.getBookSourceByUrl(
        newSource.origin,
      );
      if (canCommit?.call() == false) return null;
      if (source == null) {
        _errorMessage = '未找到目标书源';
        return null;
      }

      final settings = _getSourceSettings?.call();
      final effectiveTimeoutSeconds = math.max(
        15,
        settings?.changeSourceTimeout ?? 60,
      );
      final timeout = Duration(seconds: effectiveTimeoutSeconds);
      final cacheKey = '${newSource.origin}@${newSource.bookUrl}';

      // 迁移阅读进度：优先取“当前章节标题”，用于跨书源目录对齐
      final trial = bookshelfSnapshot == null;
      final originalUrl = TrialBookUrl.sourceUrl(oldBook.bookUrl);
      final oldTocUrl = trial && originalUrl == oldBook.bookUrl
          ? TrialBookUrl.scoped(originalUrl, oldBook.origin)
          : oldBook.bookUrl;
      final reversed = reverseToc ?? await readTocReversed(oldBook);
      final oldChapters = await _chapterRepository.getChaptersByBookUrl(
        oldTocUrl,
      );
      if (canCommit?.call() == false) return null;
      String? oldTitleAt(int index) => index < 0 || index >= oldChapters.length
          ? null
          : oldChapters[reversed ? oldChapters.length - 1 - index : index]
                .title;
      final oldIndex = oldBook.durChapterIndex;
      final currentChapterTitle =
          oldBook.durChapterTitle?.trim().isNotEmpty == true
          ? oldBook.durChapterTitle
          : oldTitleAt(oldIndex);

      // 构建新书籍（对齐 Android：更换 bookUrl，而不是仅改 origin）
      var newBook = Book(
        bookUrl: trial
            ? TrialBookUrl.scoped(newSource.bookUrl, newSource.origin)
            : newSource.bookUrl,
        tocUrl: newSource.tocUrl ?? '',
        origin: newSource.origin,
        originName: newSource.originName,
        name: oldBook.name,
        author: oldBook.author,
        charset: oldBook.charset,
        kind: newSource.searchBook.kind ?? oldBook.kind,
        coverUrl: newSource.coverUrl ?? oldBook.coverUrl,
        customCoverUrl: oldBook.customCoverUrl,
        intro: newSource.intro ?? oldBook.intro,
        customIntro: oldBook.customIntro,
        customTag: oldBook.customTag,
        type: oldBook.type,
        group: oldBook.group,
        latestChapterTitle: newSource.latestChapterTitle,
        latestChapterTime: oldBook.latestChapterTime,
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
        lastCheckCount: 0,
        totalChapterNum: 0,
        durChapterIndex: oldBook.durChapterIndex,
        durChapterPos: 0,
        durChapterTime: oldBook.durChapterTime,
        durChapterTitle: oldBook.durChapterTitle,
        wordCount: oldBook.wordCount,
        canUpdate: oldBook.canUpdate,
        order: oldBook.order,
        originOrder: oldBook.originOrder,
        variable: newSource.searchBook.variable ?? oldBook.variable,
        readConfig: oldBook.readConfig,
        syncTime: oldBook.syncTime,
        tocRule: oldBook.tocRule,
      );
      newBook = _mergeBookMetaFromCache(newBook, cacheKey);

      // 优先复用已加载目录；若未命中则发起一次加载（并复用进行中的同 key 请求）
      var newChapters = _chapterCache[cacheKey];
      if (newChapters == null || newChapters.isEmpty) {
        newChapters = await getChapterList(
          newSource,
          timeout: timeout,
          tryLoadBookInfoIfNeeded: true,
        );
      }
      if (canCommit?.call() == false) return null;
      newBook = _mergeBookMetaFromCache(newBook, cacheKey);

      if (newChapters == null || newChapters.isEmpty) {
        _errorMessage = '无法获取新书源的章节列表';
        return null;
      }

      // Match in the order the reader will use, but persist the canonical TOC.
      final readingOrder = reversed
          ? newChapters.reversed.toList()
          : newChapters;
      final match = matchChapter(
        currentChapterTitle,
        readingOrder,
        reversed: reversed,
        oldIndex: oldIndex,
        oldVolume: oldTitleAt(oldIndex)?.trim() == currentChapterTitle?.trim()
            ? chapterVolumeAt(
                oldChapters,
                reversed ? oldChapters.length - 1 - oldIndex : oldIndex,
              )
            : null,
      );
      if (reviewAlignment == null &&
          (match.reason == ChapterMatch.sameIndex ||
              match.reason == ChapterMatch.first)) {
        _errorMessage = '无法确认目标章节，请确认阅读位置后再换源';
        return null;
      }
      final selected = reviewAlignment == null
          ? match.index
          : await reviewAlignment((
              oldBook: oldBook,
              oldTitle: currentChapterTitle,
              previousOldTitle: oldTitleAt(oldIndex - 1),
              nextOldTitle: oldTitleAt(oldIndex + 1),
              chapters: readingOrder,
              suggestedIndex: match.index,
              match: match.reason,
            ));
      if (selected == null || canCommit?.call() == false) return null;
      RangeError.checkValidIndex(selected, readingOrder);
      final newChapterIndex = selected;
      final targetChapter = readingOrder[newChapterIndex].copyWith(
        bookUrl: newBook.bookUrl,
        index: newChapterIndex,
      );

      newBook = newBook.copyWith(
        durChapterIndex: newChapterIndex,
        durChapterTitle: targetChapter.title,
        // Different editions don't share character offsets.
        durChapterPos: 0,
        totalChapterNum: newChapters.length,
        latestChapterTitle: resolveLatestChapterTitle(
          newChapters,
          preferredTitle: newBook.latestChapterTitle,
        ),
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
      );
      // Never validate through the reader cache: a different source can share
      // both the book URL and chapter index with the old source.
      final nextIndex = newChapterIndex + 1;
      final probe = await _bookSourceService.probeChapterContent(
        source,
        newBook,
        targetChapter,
        nextChapterUrl: nextIndex < readingOrder.length
            ? readingOrder[nextIndex].url
            : null,
        timeout: timeout,
      );
      if (canCommit?.call() == false || _disposed) return null;
      if (!identical(_currentBook, current)) {
        _errorMessage = '当前书籍已改变，请重新换源';
        return null;
      }
      final body = probe.content;
      // A cacheable string can still be an HTTP 200 error page. Reject it
      // before preparing a replacement reader or committing any side effects.
      final issue = body == null
          ? null
          : ChapterCacheRepository.onlineBodyIssue(
              source.bookSourceType,
              targetChapter,
              body,
            );
      if (issue == ChapterBodyIssue.login) {
        _needsLoginException = NeedsLoginException.loginPage(
          bookSourceName: source.bookSourceName,
          bookSourceUrl: source.bookSourceUrl,
          loginUrl: source.loginUrl,
        );
        _errorMessage = '请登录目标书源后重试获取章节正文';
        return null;
      }
      if (body == null ||
          issue != null ||
          (targetChapter.isVolume && body.trim() == targetChapter.title)) {
        _errorMessage = '无法获取新书源的章节正文：${targetChapter.title}';
        return null;
      }

      // A scoped trial must not appear to switch to an edition whose raw
      // identity is already owned by a shelf entry.
      if (trial) {
        final targetShelf = await _bookRepository.getBookByUrl(newSource.bookUrl);
        if (canCommit?.call() == false || _disposed) return null;
        if (targetShelf != null) {
          _errorMessage = '目标书籍已在书架，无法覆盖其阅读进度';
          return null;
        }
      }

      final canonicalChapters = [
        for (final (index, chapter) in newChapters.indexed)
          chapter.copyWith(
            bookUrl: newBook.bookUrl,
            index: index,
            isCached: false,
            chapterSize: 0,
          ),
      ];
      if (onPrepareReader != null) {
        await onPrepareReader(
          newBook,
          reversed
              ? [
                  for (final (index, chapter)
                      in canonicalChapters.reversed.indexed)
                    chapter.copyWith(index: index),
                ]
              : canonicalChapters,
          body,
        );
      }

      onCommitStarted?.call();
      final committed = await _bookRepository.commitSourceChange(
        bookshelfSnapshot ?? current,
        newBook,
        canonicalChapters,
        _chapterRepository,
        bookshelfSnapshot != null,
        canCommit: () =>
            !_disposed &&
            identical(_currentBook, current) &&
            canCommit?.call() != false,
      );
      if (!committed) return null;
      try {
        probe.saveVariables?.call();
      } catch (e) {
        AppLogger.instance.debug(
          'Failed to save confirmed chapter variables: $e',
        );
      }
      try {
        await _chapterCacheRepository.writeOnlineChapter(
          newBook,
          targetChapter,
          body,
        );
      } catch (e) {
        AppLogger.instance.debug('Failed to cache confirmed chapter: $e');
      }

      if (_disposed || !identical(_currentBook, current)) return newBook;
      _bookshelfSnapshot = bookshelfSnapshot == null ? null : newBook;
      _currentBook = newBook;
      notifyListeners();
      AppLogger.instance.debug('Source changed successfully');
      return newBook;
    } on NeedsLoginException catch (e) {
      if (canCommit?.call() == false) return null;
      _needsLoginException = e;
      _errorMessage = e.userFriendlyMessage;
      AppLogger.instance.debug('Change source requires login: $e');
      return null;
    } catch (e) {
      if (canCommit?.call() == false) return null;
      _errorMessage = '切换书源失败：${e is StateError ? e.message : e}';
      AppLogger.instance.debug('Change source error: $e');
      return null;
    }
  }

  /// 对比两个书源
  Map<String, dynamic> compareSource(SearchBookResult result) {
    if (_currentBook == null) return {};

    final currentCount = _currentBook!.totalChapterNum;
    final currentCountDisplay = currentCount > 0 ? '$currentCount章' : '未知';

    final newCount = result.chapterCount;
    final tocKey = '${result.origin}@${result.bookUrl}';
    final newCountDisplay = result.tocLoaded
        ? (newCount > 0 ? '$newCount章' : '未知')
        : (_tocPendingKeys.contains(tocKey) ? '加载中' : '未知');

    return {
      'chapterCount': {
        'current': currentCount,
        'new': newCount,
        'currentDisplay': currentCountDisplay,
        'newDisplay': newCountDisplay,
        'better':
            result.tocLoaded && currentCount > 0 && newCount > currentCount,
      },
      'latestChapter': {
        'current': _currentBook!.latestChapterTitle ?? '未知',
        'new': result.displayLatestChapter,
        'better': result.latestChapterTitle != null,
      },
      'similarity': {
        'value': result.similarity,
        'display': result.displaySimilarity,
      },
      'sourceWeight': {'value': result.sourceScore},
    };
  }

  String debugCacheState(SearchBookResult result) {
    final key = '${result.origin}@${result.bookUrl}';
    final cached = _chapterCache[key];
    return 'tocLoaded=${result.tocLoaded}, '
        'chapterCount=${result.chapterCount}, '
        'cacheHit=${_chapterCache.containsKey(key)}, '
        'cachedLen=${cached?.length ?? -1}';
  }

  /// 清除搜索结果
  void clearResults() {
    _resetSearchState();
    notifyListeners();
  }

  String _buildSessionKey(Book book) {
    final name = book.name.trim().toLowerCase();
    final author = book.author.trim().toLowerCase();
    return '$name@$author#${book.type}';
  }

  bool _isCurrentSearch(int generation) =>
      !_disposed && generation == _searchGeneration;

  void _resetSearchState() {
    _invalidateSearch();
    _searchProgress = 0;
    _totalSources = 0;
    _currentSearchingSource = '';
    _searchResults.clear();
    _remainingSources.clear();
    _searchQueue.clear();
    _chapterCache.clear();
    _resolvedBookCache.clear();
    _dedupMap.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    _resetSearchState();
    super.dispose();
  }
}

class _TocLoadRequest {
  final String key;
  final SearchBookResult result;
  final Duration timeout;

  const _TocLoadRequest({
    required this.key,
    required this.result,
    required this.timeout,
  });
}

/// 书源排序类型
enum SourceSortType {
  similarity, // 按相似度
  latestChapter, // 按最新章节
  chapterCount, // 按章节数量
  sourceWeight, // 按书源权重
}

/// 排序类型扩展
extension SourceSortTypeExtension on SourceSortType {
  String get displayName {
    switch (this) {
      case SourceSortType.similarity:
        return '按相似度';
      case SourceSortType.latestChapter:
        return '按最新章节';
      case SourceSortType.chapterCount:
        return '按章节数量';
      case SourceSortType.sourceWeight:
        return '按书源权重';
    }
  }
}
