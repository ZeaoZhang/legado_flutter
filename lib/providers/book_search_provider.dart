import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart' as diag;
import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/models/search_session.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/models/settings/source_settings.dart';
import 'package:legado_ios/ui/widgets/empty_state_widget.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/repositories/search_session_repository.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

/// 排序类型枚举
enum SortType {
  defaultOrder, // 默认（按搜索到的顺序）
  byName, // 按书名
  byAuthor, // 按作者
  bySource, // 按书源
  byLatest, // 按最新章节
}

/// 书籍搜索Provider（阶段6增强版）
///
/// [PHASE 6 ENHANCED] 增强的搜索Provider，包含用户友好的错误信息和空状态处理
class BookSearchProvider extends ChangeNotifier {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );
  static const bool _disableBatchPauseForE2e = bool.fromEnvironment(
    'LEGADO_E2E_DISABLE_BATCH_PAUSE',
    defaultValue: false,
  );
  static const bool _recycleJsEnginePerSource = bool.fromEnvironment(
    'LEGADO_SEARCH_RECYCLE_JS_ENGINE_PER_SOURCE',
    defaultValue: false,
  );
  static const int _recycleJsEngineInterval = int.fromEnvironment(
    'LEGADO_SEARCH_RECYCLE_JS_ENGINE_INTERVAL',
    defaultValue: 50,
  );
  static const int _e2eMaxSearchConcurrency = 1;
  static const int _jsHeavyMaxSearchConcurrency = 1;
  static const int _defaultMaxConcurrency = 8;
  static const int _absoluteMaxSearchConcurrency = 9;

  final BookSourceService _bookSourceService;
  final BookSourceRepository _bookSourceRepository;
  final BookRepository _bookRepository;
  final SearchRepository _searchRepository;
  final SourceSettings Function()? _getSourceSettings;
  bool _pendingJsEngineRecycle = false;

  bool _isJsHeavySearchSource(BookSource source) {
    bool hasExplicitJs(String? value) {
      final text = value?.trim() ?? '';
      return text.contains('@js:') || text.contains('<js>');
    }

    final rule = source.ruleSearch;
    return source.jsLib?.trim().isNotEmpty == true ||
        hasExplicitJs(source.searchUrl) ||
        _hasExecutableTemplateInSearchUrl(source.searchUrl) ||
        hasExplicitJs(rule?.bookList) ||
        hasExplicitJs(rule?.name) ||
        hasExplicitJs(rule?.author) ||
        hasExplicitJs(rule?.kind) ||
        hasExplicitJs(rule?.intro) ||
        hasExplicitJs(rule?.coverUrl) ||
        hasExplicitJs(rule?.bookUrl) ||
        hasExplicitJs(rule?.lastChapter) ||
        hasExplicitJs(rule?.updateTime) ||
        hasExplicitJs(rule?.wordCount) ||
        _hasExecutableTemplateInSearchUrl(rule?.bookList) ||
        _hasExecutableTemplateInSearchUrl(rule?.name) ||
        _hasExecutableTemplateInSearchUrl(rule?.author) ||
        _hasExecutableTemplateInSearchUrl(rule?.bookUrl) ||
        _hasExecutableTemplateInSearchUrl(rule?.coverUrl) ||
        _hasExecutableTemplateInSearchUrl(rule?.intro);
  }

  bool _hasExecutableTemplateInSearchUrl(String? value) {
    final text = value?.trim() ?? '';
    if (!text.contains('{{')) {
      return false;
    }

    final templatePattern = RegExp(r'\{\{([\s\S]*?)\}\}');
    for (final match in templatePattern.allMatches(text)) {
      final expression = match.group(1)?.trim() ?? '';
      if (expression.isEmpty || _isPlainSearchPlaceholder(expression)) {
        continue;
      }

      if (expression.contains('\n') ||
          expression.contains(';') ||
          expression.contains('java.') ||
          expression.contains('cookie.') ||
          expression.contains('source.') ||
          expression.contains('JSON.') ||
          expression.contains('org.') ||
          expression.contains('baseUrl') ||
          expression.contains('result') ||
          expression.contains('.match(') ||
          _containsAssignmentOperator(expression)) {
        return true;
      }
    }

    return false;
  }

  bool _isPlainSearchPlaceholder(String expression) {
    return expression == 'key' ||
        expression == 'page' ||
        expression == 'searchKey' ||
        expression == 'keyword';
  }

  bool _containsAssignmentOperator(String expression) {
    for (var i = 0; i < expression.length; i++) {
      if (expression.codeUnitAt(i) != 0x3d) {
        continue;
      }
      final previous = i > 0 ? expression[i - 1] : '';
      final next = i + 1 < expression.length ? expression[i + 1] : '';
      if (previous == '=' ||
          previous == '!' ||
          previous == '<' ||
          previous == '>' ||
          next == '=') {
        continue;
      }
      return true;
    }
    return false;
  }

  void _performPendingJsEngineRecycleIfNeeded(BookSource nextSource) {
    if (!_pendingJsEngineRecycle) {
      return;
    }
    _pendingJsEngineRecycle = false;

    // During concurrent search, recycling is suspended to prevent dispose()
    // from racing with in-flight JS evaluations across other sources.
    // Skip the request entirely — the runtime will be recycled when the
    // suspend is lifted (via threshold-based recycling or the next batch).
    if (JsEngine.isRecycleSuspended) {
      AppLogger.instance.debug(
        '[BookSearchProvider] skip JsEngine recycle before ${nextSource.bookSourceName} '
        '(recycle suspended)',
      );
      return;
    }

    JsEngine.requestSharedRuntimeRecycle(
      'search-source-boundary:${nextSource.bookSourceName}',
    );
    AppLogger.instance.debug(
      '[BookSearchProvider] request JsEngine recycle before ${nextSource.bookSourceName}',
    );
  }

  void _scheduleJsEngineRecycleAfterSource(BookSource source) {
    if (!_recycleJsEnginePerSource || _recycleJsEngineInterval <= 0) {
      return;
    }
    if (_completedSources <= 0 ||
        _completedSources % _recycleJsEngineInterval != 0) {
      return;
    }
    if (_totalSources > 0 && _completedSources >= _totalSources) {
      AppLogger.instance.debug(
        '[BookSearchProvider] skip final JsEngine recycle after ${source.bookSourceName}',
      );
      return;
    }
    _pendingJsEngineRecycle = true;
    AppLogger.instance.debug(
      '[BookSearchProvider] schedule JsEngine recycle after ${source.bookSourceName}',
    );
  }

  BookSearchProvider({
    required BookSourceService bookSourceService,
    required BookSourceRepository bookSourceRepository,
    required BookRepository bookRepository,
    required SearchRepository searchRepository,
    SourceSettings Function()? getSourceSettings,
  }) : _bookSourceService = bookSourceService,
       _bookSourceRepository = bookSourceRepository,
       _bookRepository = bookRepository,
       _searchRepository = searchRepository,
       _getSourceSettings = getSourceSettings;

  /// 获取当前的精确搜索状态（对齐 Android PreferKey.precisionSearch）
  bool get _precisionSearch {
    return _activePrecisionSearch;
  }

  List<SearchBook> _searchResults = [];

  /// 去重映射表，用于增量合并（避免每次重建）
  /// key: 去重键（书名-作者规范化后），value: SearchBook
  final Map<String, SearchBook> _dedupMap = {};
  int _enabledSourceCount = 0;
  bool _isSearching = false;
  String _currentKeyword = '';
  String? _error;
  int _currentPage = 1;

  // 流式并行搜索相关状态（对齐 Legado Android）
  int _currentSourceIndex = 0; // 当前处理到的书源索引
  int _threadCount = 16; // 并发数（对齐 Android threadCount 默认值）
  int _activeSearchTimeoutSeconds = 30;
  int _activeMaxBooksPerSource = 0;
  bool _hasMoreSources = false;
  List<BookSource> _searchableSources = [];
  List<BookSource> _allSearchableSources = [];
  List<String> _waveSourceUrls = [];
  Set<String> _unavailableSessionSourceUrls = {};
  List<String> _scopeSourceUrls = [];
  Map<String, String> _scopeSourceFingerprints = {};
  final Map<String, int> _sourceNextPages = {};
  final Map<String, String> _sourcePageFingerprints = {};
  final Map<String, Set<String>> _sourcePageFingerprintHistory = {};
  final Map<String, int> _sourceResultCounts = {};

  // 命中书源批次控制（每批达到指定新增命中书源数量后暂停）
  int _resultBatchSize = 20; // 每批加载的命中书源数量
  int _matchedSourceCount = 0; // 当前累计命中的书源数量
  int _lastBatchMatchedSourceCount = 0; // 上一次暂停时累计命中的书源数量

  // 暂停/恢复相关状态
  bool _isPaused = false;
  bool _isStopped = false;
  SearchSession? _currentSession;
  final SearchSessionRepository _sessionRepository = SearchSessionRepository();
  final Set<String> _processedSourceUrls = {};
  Future<void>? _activeBatchFuture;
  bool _activePrecisionSearch = true;
  bool _resultsMayBeLimited = false;
  bool _dedupCapacityReached = false;
  bool _scrollPaginationEnabled = true;
  String? _sessionNotice;

  // 新增：用户友好的错误
  UserFriendlyError? _userFriendlyError;
  UserFriendlyError? get userFriendlyError => _userFriendlyError;

  // 新增：空状态类型
  EmptyStateType? _emptyStateType;
  EmptyStateType? get emptyStateType => _emptyStateType;

  // 新增：需要登录的异常
  NeedsLoginException? _needsLoginException;
  NeedsLoginException? get needsLoginException => _needsLoginException;

  // 新增：搜索进度跟踪
  int _completedSources = 0;
  int _totalSources = 0;
  final Map<String, bool> _sourceStatus = {}; // 书源 URL -> 完成状态
  final Map<String, String> _sourceNames = {};

  // 搜索聚合和诊断状态
  static int _searchIdCounter = 0;
  String? _currentSearchId;
  final Stopwatch _searchStopwatch = Stopwatch();
  StreamSubscription<BookSourceSearchFailure>? _failureSubscription;

  // 按书源URL跟踪已处理的结果类型（每个书源最多记录一次）
  final Map<String, BookSourceSearchOutcomeType> _sourceOutcomes = {};

  // 搜索终止时的计数器快照
  int _countTotalSources = 0;
  int _countSucceeded = 0;
  int _countEmpty = 0;
  int _countFailed = 0;
  int _countTimedOut = 0;
  int _countCancelled = 0;
  int _countWebViewUnavailable = 0;
  int _countRuleInvalid = 0;

  /// Navigation must not restore an anchor into a replacement search.
  String? get currentSearchId => _currentSearchId;
  @visibleForTesting
  int get countTimedOut => _countTimedOut;
  @visibleForTesting
  int get countCancelled => _countCancelled;
  @visibleForTesting
  int get countWebViewUnavailable => _countWebViewUnavailable;
  @visibleForTesting
  int get countRuleInvalid => _countRuleInvalid;
  @visibleForTesting
  int get countFailed => _countFailed;
  @visibleForTesting
  int get countSucceeded => _countSucceeded;
  @visibleForTesting
  int get countEmpty => _countEmpty;
  @visibleForTesting
  int get countTotalSources => _countTotalSources;

  // 书架缓存（用于快速查找搜索结果是否已在书架中）
  final Map<String, Book> _bookshelfByUrl = {};
  // A null entry means multiple shelf editions share this fallback key.
  final Map<(String, String, int), Book?> _bookshelfByTitleAuthorAndType = {};
  bool _keepResultOrder = false;

  // 搜索历史
  List<String> _searchHistory = [];
  static const String _historyKey = 'book_search_history';
  static const int _maxHistoryCount = 20;
  static final RegExp _punctuationNormalizeRegExp = RegExp(
    r'[\p{P}\p{S}]',
    unicode: true,
  );

  // 新增：排序类型
  SortType _sortType = SortType.defaultOrder;

  // 新增：当前搜索选项
  BookSearchOptions _currentSearchOptions = const BookSearchOptions.all();

  // Getters
  List<SearchBook> get searchResults => _searchResults;
  bool get isSearching => _isSearching;
  String get currentKeyword => _currentKeyword;
  String? get error => _error;

  bool get hasResults => _searchResults.isNotEmpty;
  bool get hasError => _error != null;

  // 新增 Getters
  // completedSources 限制为不超过 totalSources，避免 UI 显示异常（如 198/164）
  int get completedSources =>
      _completedSources > _totalSources ? _totalSources : _completedSources;
  int get totalSources => _totalSources;
  Map<String, bool> get sourceStatus => Map.unmodifiable(_sourceStatus);
  Map<String, BookSourceSearchOutcomeType> get sourceOutcomes =>
      Map.unmodifiable(_sourceOutcomes);
  Map<String, String> get sourceNames => Map.unmodifiable(_sourceNames);
  bool get resultsMayBeLimited => _resultsMayBeLimited || _dedupCapacityReached;
  int get failedSourceCount => _sourceOutcomes.values
      .where(
        (outcome) =>
            outcome == BookSourceSearchOutcomeType.failed ||
            outcome == BookSourceSearchOutcomeType.timedOut ||
            outcome == BookSourceSearchOutcomeType.webViewUnavailable ||
            outcome == BookSourceSearchOutcomeType.ruleInvalid,
      )
      .length;
  int get needsLoginSourceCount => _sourceOutcomes.values
      .where((outcome) => outcome == BookSourceSearchOutcomeType.needsLogin)
      .length;
  int get retryableSourceCount => failedSourceCount + needsLoginSourceCount;

  bool _isFailedSourceOutcome(BookSourceSearchOutcomeType? outcome) =>
      outcome == BookSourceSearchOutcomeType.failed ||
      outcome == BookSourceSearchOutcomeType.timedOut ||
      outcome == BookSourceSearchOutcomeType.webViewUnavailable ||
      outcome == BookSourceSearchOutcomeType.ruleInvalid;

  bool _canAdvanceSourcePage(String sourceUrl) {
    final outcome = _sourceOutcomes[sourceUrl];
    return _sourcesByUrl.containsKey(sourceUrl) &&
        !_unavailableSessionSourceUrls.contains(sourceUrl) &&
        !_isFailedSourceOutcome(outcome) &&
        outcome != BookSourceSearchOutcomeType.needsLogin &&
        outcome != BookSourceSearchOutcomeType.cancelled;
  }

  void _setNoResultsMessage() {
    _emptyStateType = EmptyStateType.noSearchResults;
    final retryable = retryableSourceCount;
    final allUnavailable =
        _allSearchableSources.isNotEmpty &&
        retryable >= _allSearchableSources.length;
    if (allUnavailable) {
      _userFriendlyError = UserFriendlyError(
        type: ErrorType.network,
        title: '书源未能完成搜索',
        message: needsLoginSourceCount > 0
            ? '所有书源都失败或需要登录。'
            : '本次搜索的书源均未能返回结果。',
        suggestion: '检查网络、书源规则或登录状态后重试。',
        actions: const [ErrorAction.retry],
        icon: Icons.signal_wifi_off,
      );
      return;
    }

    if (_precisionSearch) {
      _userFriendlyError = UserFriendlyError(
        type: ErrorType.unknown,
        title: '精确搜索无结果',
        message: retryable > 0
            ? '精确匹配没有结果，另有 $retryable 个书源失败或需要登录。'
            : '精确搜索模式下未找到匹配结果。',
        suggestion: '尝试关闭精确搜索或切换搜索范围。',
        actions: [
          ErrorAction.togglePrecision,
          if (_currentSearchOptions.scope != SearchScope.all)
            ErrorAction.changeScope,
          if (retryable > 0) ErrorAction.retry,
        ],
        icon: Icons.filter_alt,
      );
      return;
    }

    final restricted = _currentSearchOptions.scope != SearchScope.all;
    _userFriendlyError = UserFriendlyError(
      type: ErrorType.unknown,
      title: restricted ? '当前范围没有搜索到结果' : '没有找到搜索结果',
      message: retryable > 0 ? '另有 $retryable 个书源失败或需要登录。' : '当前书源没有返回匹配书籍。',
      suggestion: retryable > 0
          ? '可以重试失败书源，或稍后再搜索。'
          : restricted
          ? '尝试切换到全部书源以扩大搜索范围。'
          : '尝试更换关键词或搜索范围。',
      actions: [
        if (restricted) ErrorAction.changeScope,
        if (retryable > 0) ErrorAction.retry,
      ],
      icon: Icons.search_off,
    );
  }

  // 新增：搜索取消令牌
  CancelToken? _searchCancelToken;
  int _searchGeneration = 0;
  bool get hasMoreSources => _hasMoreSources;
  bool get hasMorePages => _sourceNextPages.keys.any(_canAdvanceSourcePage);
  bool get canAutoLoadNextPage => _scrollPaginationEnabled;
  int get batchSize => _threadCount; // 兼容旧 API
  int get currentBatchStart => _currentSourceIndex; // 兼容旧 API
  int get totalSearchableSources => _searchableSources.length;

  List<String> get searchHistory => List.unmodifiable(_searchHistory);
  SortType get sortType => _sortType;
  BookSearchOptions get currentSearchOptions => _currentSearchOptions;

  // 书架搜索建议
  int _suggestionGeneration = 0;
  List<Book> _bookshelfSuggestions = [];
  List<Book> get bookshelfSuggestions => _bookshelfSuggestions;

  // 暂停/恢复相关 getters
  bool get isStopped => _isStopped;
  bool get isPaused => _isPaused;
  SearchSession? get currentSession => _currentSession;
  bool get canResume => _currentSession?.canResume ?? false;
  String? get sessionNotice => _sessionNotice;

  /// 获取搜索进度（0.0 - 1.0）
  double get searchProgress {
    if (_totalSources == 0) return 0.0;
    // 使用 getter 获取限制后的值，避免进度超过 100%
    final completed = completedSources;
    return completed / _totalSources;
  }

  /// 计算搜索结果的相关性分数
  ///
  /// 分数规则：
  /// - 书名完全匹配：+100 分
  /// - 书名包含关键词：+50 分（开头额外 +20 分）
  /// - 作者完全匹配：+80 分
  /// - 作者包含关键词：+40 分
  /// - 简介包含关键词：+10 分
  /// - 书名长度惩罚：-(length / 10)
  int _calculateRelevanceScore(SearchBook result, String keyword) {
    final keywordLower = keyword.toLowerCase();
    final nameLower = result.name.toLowerCase();
    final authorLower = result.author.toLowerCase();
    final introLower = (result.intro ?? '').toLowerCase();

    int score = 0;

    // 书名完全匹配：+100 分
    if (nameLower == keywordLower) {
      score += 100;
    }
    // 书名包含关键词：+50 分
    else if (nameLower.contains(keywordLower)) {
      score += 50;
      // 关键词在开头：额外 +20 分
      if (nameLower.startsWith(keywordLower)) {
        score += 20;
      }
    }

    // 作者完全匹配：+80 分
    if (authorLower == keywordLower) {
      score += 80;
    }
    // 作者包含关键词：+40 分
    else if (authorLower.contains(keywordLower)) {
      score += 40;
    }

    // 简介包含关键词：+10 分
    if (introLower.contains(keywordLower)) {
      score += 10;
    }

    // 书名越短越相关（避免冗长标题），每 10 个字符扣 1 分
    score -= (nameLower.length ~/ 10);

    return score;
  }

  /// 初始化搜索器
  Future<void> initialize() async {
    try {
      await loadSearchHistory();
    } catch (e) {
      // 静默处理初始化错误，只记录日志
      AppLogger.instance.debug('初始化搜索器失败 (silent): $e');
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _searchGeneration++;
    _bookshelfGeneration++;
    _suggestionGeneration++;
    _searchCancelToken?.cancel('search provider disposed');
    _searchCancelToken = null;
    _failureSubscription?.cancel();
    _failureSubscription = null;
    super.dispose();
  }

  final _sourcesByUrl = <String, BookSource>{};
  final _readability = <SearchBook, int>{};

  ({String label, String details, int rank}) evidenceFor(
    BookSourceCandidate route,
  ) {
    final source = _sourcesByUrl[route.sourceUrl];
    if (source == null) return (label: '未验证', details: '源已更改或不可用', rank: 0);
    final evidence = SourceEvidence.instance.summary(
      source,
      bookUrl: route.bookUrl,
    );
    return (
      label: evidence.label,
      details: evidence.details,
      rank: evidence.rank,
    );
  }

  int _rank(SearchBook book) => _readability.putIfAbsent(book, () {
    var rank = 0;
    for (final route in book.sourceCandidates) {
      rank = math.max(rank, evidenceFor(route).rank);
      if (rank == 3) break;
    }
    return rank;
  });

  // 暂停、停止或翻页不会替换已显示的结果，不应取消书架更新。
  int _bookshelfGeneration = 0;

  /// 刷新书架缓存（用于快速查找搜索结果是否已在书架中）
  Future<void> _refreshBookshelfSet({bool notify = false}) async {
    final generation = ++_bookshelfGeneration;
    try {
      final books = await _bookRepository.getAllBooks();
      if (generation != _bookshelfGeneration) return;
      _bookshelfByUrl.clear();
      _bookshelfByTitleAuthorAndType.clear();
      for (final book in books) {
        _bookshelfByUrl[book.bookUrl] = book;
        final key = _bookshelfFallbackKey(book.name, book.author, book.type);
        if (key != null) {
          _bookshelfByTitleAuthorAndType[key] =
              _bookshelfByTitleAuthorAndType.containsKey(key) ? null : book;
        }
      }
    } catch (_) {
      // 书架读取失败不影响搜索
    }
    if (notify && generation == _bookshelfGeneration) notifyListeners();
  }

  /// 检查搜索结果是否已在书架中（对齐 Android SearchViewModel.isInBookShelf）
  bool isInBookshelf(SearchBook book) => bookshelfMatch(book) != null;

  Book? bookshelfMatch(SearchBook book) =>
      _bookshelfByUrl[book.bookUrl] ??
      _bookshelfByTitleAuthorAndType[_bookshelfFallbackKey(
        book.name,
        book.author,
        book.type,
      )];

  (String, String, int)? _bookshelfFallbackKey(
    String name,
    String author,
    int type,
  ) {
    final title = _normalizeKeyPart(name);
    final creator = _normalizeKeyPart(author);
    if (title.isEmpty || creator.isEmpty) return null;
    final media = switch (type) {
      _ when BookType.isAudio(type) => BookType.audio,
      _ when BookType.isImage(type) => BookType.image,
      _ when BookType.isFile(type) => BookType.file,
      _ when BookType.isText(type) => BookType.text,
      _ => type,
    };
    return (title, creator, media);
  }

  // Subsequent waves append so a visible row keeps its scroll position.
  void keepResultOrder() => _keepResultOrder = true;

  /// 刷新书架状态并通知监听者（供 UI 层在加入/移除书架后调用）
  Future<void> refreshBookshelfStatus() => _refreshBookshelfSet(notify: true);

  /// 输入变化时查询书架建议（UI 层负责防抖）
  Future<void> onSearchQueryChanged(String query) async {
    final generation = ++_suggestionGeneration;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      if (_bookshelfSuggestions.isNotEmpty) {
        _bookshelfSuggestions = [];
        notifyListeners();
      }
      return;
    }
    try {
      final matches = await _bookRepository.searchBooks(trimmed, limit: 5);
      if (generation != _suggestionGeneration) return;
      _bookshelfSuggestions = matches;
      notifyListeners();
    } catch (_) {
      // 书架查询失败不影响搜索
    }
  }

  /// 搜索书籍（流式并行版，对齐 Legado Android SearchModel）
  ///
  /// 并发模型：保持 N 个并发请求持续运行，一个完成立即发起下一个
  /// 对齐 Android flatMapMerge(concurrency) 行为
  ///
  /// 默认搜索所有启用的书源，如需指定搜索范围请使用 [searchBooksWithOptions]
  Future<void> searchBooks(String keyword, {bool clearPrevious = true}) async {
    return searchBooksWithOptions(
      keyword,
      options: const BookSearchOptions.all(),
      clearPrevious: clearPrevious,
    );
  }

  /// 搜索书籍（带搜索选项）
  ///
  /// [keyword] 搜索关键词
  /// [options] 搜索选项，支持指定单个书源、分组或自定义列表
  /// [clearPrevious] 是否清除之前的搜索结果
  Future<void> searchBooksWithOptions(
    String keyword, {
    required BookSearchOptions options,
    bool clearPrevious = true,
    Future<bool> Function(SearchCandidates)? confirm,
    SearchCandidates? imported,
  }) async {
    final trimmedKeyword = keyword.trim();
    if (trimmedKeyword.isEmpty) {
      // 空关键词不设置错误，让页面保持正常状态
      // UI 层应该在调用前校验，或用 SnackBar 提示
      notifyListeners();
      return;
    }

    _suggestionGeneration++;
    _bookshelfSuggestions = [];
    final previousBatch = _activeBatchFuture;
    final previousCancelToken = _searchCancelToken;
    final searchGeneration = ++_searchGeneration;
    previousCancelToken?.cancel('cancel previous search');
    final searchCancelToken = CancelToken();
    _searchCancelToken = searchCancelToken;
    _isSearching = true;
    _isPaused = false;
    _isStopped = false;
    _scrollPaginationEnabled = true;
    _currentKeyword = trimmedKeyword;
    _currentPage = 1;
    _hasMoreSources = false;
    _currentSourceIndex = 0;
    _completedSources = 0;
    _totalSources = 0;
    _searchableSources = [];
    _allSearchableSources = [];
    _waveSourceUrls = [];
    _unavailableSessionSourceUrls.clear();
    _scopeSourceUrls = [];
    _scopeSourceFingerprints.clear();
    _currentSearchId = null;
    _failureSubscription?.cancel();
    _failureSubscription = null;
    _processedSourceUrls.clear();
    _sourceStatus.clear();
    _sourceOutcomes.clear();
    _sourceNames.clear();
    _sourceNextPages.clear();
    _sourcePageFingerprints.clear();
    _sourcePageFingerprintHistory.clear();
    _sourceResultCounts.clear();
    _resultsMayBeLimited = false;
    _dedupCapacityReached = false;
    _error = null;
    _userFriendlyError = null;
    _emptyStateType = null;
    _needsLoginException = null;
    if (clearPrevious) {
      _bookshelfGeneration++;
      _keepResultOrder = false;
      _searchResults.clear();
      _clearDedupMap();
    }

    // 保存当前搜索选项
    final requestOptions = _snapshotSearchOptions(options);
    _currentSearchOptions = requestOptions;
    _activePrecisionSearch = _getSourceSettings?.call().precisionSearch ?? true;
    _sessionNotice = null;
    _isPaused = false;
    final previousSession = _currentSession;
    _currentSession = null;
    if (previousSession != null) {
      unawaited(_sessionRepository.deleteSession(previousSession.id));
    }
    notifyListeners();

    late final SearchCandidates selection;
    // A replacement must not start new work while the old source engine still
    // owns a request or a JS runtime slot.
    try {
      if (previousBatch != null) await previousBatch;
      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) {
        return;
      }

      // This read supersedes any pending shelf refresh. Retained rows still
      // need the update even if the search stops before it can publish results.
      await _refreshBookshelfSet(notify: hasResults);

      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) {
        return;
      }

      // 根据选项获取可搜索的书源
      selection =
          imported ??
          await SearchCandidates.load(
            requestOptions,
            repository: _bookSourceRepository,
          );
      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) return;
      if (selection.count > 0 && confirm != null) {
        final approved = await confirm(selection);
        if (!_isCurrentSearch(searchGeneration, searchCancelToken)) return;
        if (!approved) {
          _isSearching = false;
          _searchCancelToken = null;
          notifyListeners();
          return;
        }
      }
      await SourceEvidence.instance.load();
      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) return;
      if (!selection.isCurrent) {
        _isSearching = false;
        _searchCancelToken = null;
        _sessionNotice = '书源配置已变化，未发送关键词。请重新搜索并确认范围。';
        notifyListeners();
        return;
      }
      _searchableSources = List.of(selection.sources);
      _enabledSourceCount = selection.enabledCount;
    } catch (error, stackTrace) {
      if (_isCurrentSearch(searchGeneration, searchCancelToken)) {
        AppLogger.instance.error('加载搜索书源失败', error, stackTrace);
        _error = error.toString();
        _emptyStateType = EmptyStateType.error;
        _isSearching = false;
        _searchCancelToken = null;
        notifyListeners();
      }
      return;
    }
    _allSearchableSources = List<BookSource>.from(_searchableSources);
    _sourcesByUrl
      ..clear()
      ..addEntries(
        _allSearchableSources.map((s) => MapEntry(s.bookSourceUrl, s)),
      );
    _waveSourceUrls = _searchableSources
        .map((source) => source.bookSourceUrl)
        .toList(growable: false);
    _scopeSourceUrls = List.of(_waveSourceUrls);
    _scopeSourceFingerprints = Map.of(selection.fingerprints);
    _sourceNextPages.clear();
    _sourcePageFingerprints.clear();
    _sourcePageFingerprintHistory.clear();
    _sourceResultCounts.clear();

    if (!_isCurrentSearch(searchGeneration, searchCancelToken)) {
      return;
    }

    if (_searchableSources.isEmpty) {
      _emptyStateType = EmptyStateType.noSources;
      _userFriendlyError = UserFriendlyError(
        type: ErrorType.unknown,
        title: selection.title,
        message: selection.explanation.replaceFirst(
          '${selection.title} · ',
          '',
        ),
        suggestion: '导入、启用书源或修改范围后再搜。',
        actions: const [ErrorAction.updateSource],
        icon: Icons.source,
      );
      if (_isCurrentSearch(searchGeneration, searchCancelToken)) {
        _isSearching = false;
        _searchCancelToken = null;
      }
      notifyListeners();
      return;
    }

    JsEngine.suspendRecycle();
    _completedSources = 0;
    _sourceNames
      ..clear()
      ..addEntries(
        _allSearchableSources.map(
          (source) => MapEntry(source.bookSourceUrl, source.bookSourceName),
        ),
      );
    _resultsMayBeLimited = false;
    _dedupCapacityReached = false;

    // 读取设置中的并发配置（对齐 Android）
    final settings = _getSourceSettings?.call();
    _threadCount = _configuredSearchConcurrency(settings);
    _currentSourceIndex = 0;
    _resultBatchSize = math.max(1, settings?.searchResultBatchSize ?? 20);
    _activeSearchTimeoutSeconds = math.max(1, settings?.searchTimeout ?? 30);
    _activeMaxBooksPerSource = math.max(0, settings?.maxBooksPerSource ?? 0);
    _matchedSourceCount = 0;
    _lastBatchMatchedSourceCount = 0;

    // 初始化总书源数量
    _totalSources = _searchableSources.length;
    _hasMoreSources = _currentSourceIndex < _totalSources;

    // 初始化搜索聚合状态
    _searchIdCounter++;
    _currentSearchId =
        'search_${_searchIdCounter}_${DateTime.now().millisecondsSinceEpoch}';
    _searchStopwatch
      ..reset()
      ..start();
    _countTotalSources = _searchableSources.length;
    _countSucceeded = 0;
    _countEmpty = 0;
    _countFailed = 0;
    _countTimedOut = 0;
    _countCancelled = 0;
    _countWebViewUnavailable = 0;
    _countRuleInvalid = 0;

    // 订阅服务层失败事件
    final searchId = _currentSearchId!;
    _failureSubscription?.cancel();
    _failureSubscription = BookSourceService.searchFailures
        .where((event) => event.searchId == searchId)
        .listen(_onSourceFailure);

    // Record an accepted query even when the reader picks an early result.
    unawaited(addToHistory(trimmedKeyword));
    notifyListeners();

    Future<void>? ownedBatchFuture;
    try {
      ownedBatchFuture = _searchCurrentBatch(
        trimmedKeyword,
        pauseAfterResultBatch: !_disableBatchPauseForE2e,
        searchId: searchId,
        searchGeneration: searchGeneration,
      );
      _activeBatchFuture = ownedBatchFuture;
      await ownedBatchFuture;
      if (identical(_activeBatchFuture, ownedBatchFuture)) {
        _activeBatchFuture = null;
      }

      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) {
        return;
      }

      if (!_hasMoreSources) {
        _searchStopwatch.stop();
        _finalizeSearch(trimmedKeyword, cancelled: false);
      }

      if (_searchResults.isEmpty) _setNoResultsMessage();
    } on NeedsLoginException catch (e) {
      if (_isCurrentSearch(searchGeneration, searchCancelToken)) {
        _error = '需要登录: ${e.message}';
        _emptyStateType = EmptyStateType.error;
        AppLogger.instance.debug('搜索需要登录: ${e.message}');
        _searchStopwatch.stop();
        _finalizeSearch(trimmedKeyword, cancelled: true);
      }
      return;
    } catch (e) {
      if (_isCurrentSearch(searchGeneration, searchCancelToken) &&
          !_isExpectedCancelError(e)) {
        _error = e.toString();
        _emptyStateType = EmptyStateType.error;
        _searchStopwatch.stop();
        _finalizeSearch(trimmedKeyword, cancelled: true);
      }
      // expected cancel: don't finalize, keep subscription alive for resume
      return;
    } finally {
      if (ownedBatchFuture != null &&
          identical(_activeBatchFuture, ownedBatchFuture)) {
        _activeBatchFuture = null;
      }
      if (_isCurrentSearch(searchGeneration, searchCancelToken)) {
        // 排序和去重
        if (_searchResults.isNotEmpty) {
          _searchResults = _deduplicateResults(_searchResults);
          _sortSearchResults();
        }

        _searchCancelToken = null;
        _isSearching = false;
        if (clearPrevious || hasResults) {
          notifyListeners();
        }
      }
      // Each search invocation owns one recycle suspension. A superseded
      // invocation still releases it after its in-flight work has drained.
      JsEngine.resumeRecycle();
    }
  }

  int _safeSearchConcurrency({required int requested, required int maximum}) {
    return math.max(
      1,
      math.min(_absoluteMaxSearchConcurrency, math.min(requested, maximum)),
    );
  }

  int _configuredSearchConcurrency(SourceSettings? settings) {
    var concurrency = _safeSearchConcurrency(
      requested: settings?.searchBatchSize ?? 16,
      maximum: settings?.maxSearchConcurrent ?? _defaultMaxConcurrency,
    );
    if (_isE2eMode) {
      concurrency = math.min(concurrency, _e2eMaxSearchConcurrency);
    }
    return concurrency;
  }

  BookSearchOptions _snapshotSearchOptions(BookSearchOptions options) {
    switch (options.scope) {
      case SearchScope.all:
        return BookSearchOptions.all(type: options.sourceType);
      case SearchScope.singleSource:
        return BookSearchOptions.singleSource(
          options.sourceUrl ?? '',
          type: options.sourceType,
        );
      case SearchScope.group:
        return BookSearchOptions.group(
          options.groupName ?? '',
          type: options.sourceType,
        );
      case SearchScope.customList:
        return BookSearchOptions.customList(
          List<String>.unmodifiable(options.sourceUrls ?? const <String>[]),
          groupNames: options.groupNames == null
              ? null
              : List.unmodifiable(options.groupNames!),
          type: options.sourceType,
        );
    }
  }

  /// 停止搜索
  void stopSearch() {
    if (_isSearching || _isPaused || _hasMoreSources || hasMorePages) {
      _searchGeneration++;
      _isSearching = false;
      _isPaused = false;
      _isStopped = true;
      _sessionNotice = null;
      _hasMoreSources = false;
      _scrollPaginationEnabled = false;
      _sourceNextPages.clear();
      _markOutstandingSourcesCancelled();
      // 取消底层网络请求
      _searchCancelToken?.cancel('user stopped search');
      _searchCancelToken = null;
      _searchStopwatch.stop();
      if (_failureSubscription != null && _currentSearchId != null) {
        _finalizeSearch(_currentKeyword, cancelled: true);
      }
      final session = _currentSession;
      _currentSession = null;
      if (session != null) {
        unawaited(_sessionRepository.deleteSession(session.id));
        unawaited(_sessionRepository.setActiveSession(null));
      }
      notifyListeners();
      AppLogger.instance.debug('搜索已停止');
    }
  }

  /// 重置搜索页的瞬时状态。
  ///
  /// 默认保留可恢复的暂停会话，避免误伤“恢复搜索”能力。
  void resetSearchViewState({
    bool preservePausedSession = true,
    bool notify = true,
  }) {
    final shouldPreserveSession =
        preservePausedSession && (_currentSession?.canResume ?? false);

    _searchGeneration++;
    _bookshelfGeneration++;
    _suggestionGeneration++;
    _bookshelfSuggestions = [];
    _bookshelfByUrl.clear();
    _bookshelfByTitleAuthorAndType.clear();
    _sessionNotice = null;
    _searchStopwatch.stop();
    _searchCancelToken?.cancel('reset search view state');
    _searchCancelToken = null;
    _isSearching = false;
    _isPaused = false;
    _isStopped = false;
    _scrollPaginationEnabled = false;
    _failureSubscription?.cancel();
    _failureSubscription = null;
    _currentSearchId = null;

    _keepResultOrder = false;
    _searchResults.clear();
    _clearDedupMap();
    _currentKeyword = '';
    _error = null;
    _currentPage = 1;

    _currentSourceIndex = 0;
    _threadCount = 16;
    _hasMoreSources = false;
    _searchableSources = [];
    _resultBatchSize = 20;
    _matchedSourceCount = 0;
    _lastBatchMatchedSourceCount = 0;

    _userFriendlyError = null;
    _emptyStateType = null;
    _needsLoginException = null;
    _completedSources = 0;
    _processedSourceUrls.clear();
    _totalSources = 0;
    _sourceStatus.clear();
    _sourceOutcomes.clear();
    _sourceNames.clear();
    _sourceNextPages.clear();
    _sourcePageFingerprints.clear();
    _sourcePageFingerprintHistory.clear();
    _sourceResultCounts.clear();
    _allSearchableSources.clear();
    _waveSourceUrls = [];
    _unavailableSessionSourceUrls.clear();
    _scopeSourceUrls.clear();
    _scopeSourceFingerprints.clear();
    _enabledSourceCount = 0;
    _resultsMayBeLimited = false;
    _dedupCapacityReached = false;
    _sortType = SortType.defaultOrder;
    _currentSearchOptions = const BookSearchOptions.all();

    if (!shouldPreserveSession) {
      final session = _currentSession;
      _currentSession = null;
      if (session != null) {
        unawaited(_sessionRepository.deleteSession(session.id));
      }
    }

    if (notify) {
      notifyListeners();
    }
  }

  /// 暂停搜索（保存当前状态，可恢复）
  Future<void> pauseSearch() async {
    if (!_isSearching || _isPaused || _totalSources == 0) return;

    final activeBatch = _activeBatchFuture;
    final previousSession = _currentSession;
    _isPaused = true;
    final pauseGeneration = ++_searchGeneration;
    _isSearching = false;
    _scrollPaginationEnabled = false;
    _searchCancelToken?.cancel('user paused search');
    _searchCancelToken = null;

    // Wait until cancelled source requests have released their resources. They
    // are not marked processed, so resume will retry them from the snapshot.
    await activeBatch;
    if (!_isPaused || pauseGeneration != _searchGeneration) return;
    _activeBatchFuture = null;
    _markOutstandingSourcesCancelled();
    _currentSourceIndex = _searchableSources.indexWhere(
      (source) => !_processedSourceUrls.contains(source.bookSourceUrl),
    );
    if (_currentSourceIndex < 0) {
      _currentSourceIndex = _searchableSources.length;
    }
    _hasMoreSources = _processedSourceUrls.length < _totalSources;
    if (!_hasMoreSources) {
      _isPaused = false;
      notifyListeners();
      return;
    }

    // 保存搜索会话状态
    final pausedSession = SearchSession(
      id: '${DateTime.now().microsecondsSinceEpoch}_${_currentKeyword.hashCode}',
      keyword: _currentKeyword,
      results: List.from(_searchResults),
      status: SearchSessionStatus.paused,
      progress: searchProgress,
      completedSourceCount: _completedSources,
      totalSourceCount: _totalSources,
      currentBatchStart: _currentSourceIndex, // 使用新变量
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      batchSize: _threadCount, // 使用新变量
      maxBooksPerSource: _activeMaxBooksPerSource,
      searchTimeoutSeconds: _activeSearchTimeoutSeconds,
      resultBatchSize: _resultBatchSize,
      processedSourceUrls: Set.from(_processedSourceUrls),
      sourceUrls: List.of(_scopeSourceUrls),
      waveSourceUrls: List.of(_waveSourceUrls),
      sourceNextPages: Map.of(_sourceNextPages),
      sourcePageFingerprints: Map.of(_sourcePageFingerprints),
      sourcePageFingerprintHistory: {
        for (final entry in _sourcePageFingerprintHistory.entries)
          entry.key: Set.of(entry.value),
      },
      sourceResultCounts: Map.of(_sourceResultCounts),
      sourceFingerprints: Map.of(_scopeSourceFingerprints),
      options: _currentSearchOptions,
      precisionSearch: _activePrecisionSearch,
      currentPage: _currentPage,
      sortType: _sortType.name,
    );
    _currentSession = pausedSession;

    // 持久化到本地存储
    await _sessionRepository.saveSession(pausedSession);
    if (previousSession != null) {
      await _sessionRepository.deleteSession(previousSession.id);
    }
    if (pauseGeneration != _searchGeneration || !_isPaused) {
      await _sessionRepository.deleteSession(pausedSession.id);
      return;
    }
    await _sessionRepository.setActiveSession(pausedSession.id);
    if (pauseGeneration != _searchGeneration || !_isPaused) {
      await _sessionRepository.deleteSession(pausedSession.id);
      return;
    }

    notifyListeners();
    AppLogger.instance.debug(
      '搜索已暂停: ${pausedSession.id}, 进度: ${pausedSession.progressPercent}',
    );
  }

  /// 恢复搜索
  Future<void> resumeSearch() async {
    final session = _currentSession;
    if (_isSearching || session == null || !session.canResume) {
      AppLogger.instance.debug('无法恢复搜索: 没有可恢复的会话');
      return;
    }

    final searchGeneration = ++_searchGeneration;
    final searchCancelToken = CancelToken();
    _searchCancelToken = searchCancelToken;
    _isPaused = false;
    _isSearching = true;
    _scrollPaginationEnabled = false;
    _currentKeyword = session.keyword;
    _currentSearchOptions = session.options ?? const BookSearchOptions.all();
    _activePrecisionSearch = session.precisionSearch;
    _currentPage = session.currentPage;
    _sessionNotice = null;
    _sortType = SortType.values.firstWhere(
      (value) => value.name == session.sortType,
      orElse: () => SortType.defaultOrder,
    );
    _processedSourceUrls
      ..clear()
      ..addAll(session.processedSourceUrls);
    _completedSources = _processedSourceUrls.length;
    _totalSources = session.totalSourceCount;
    final currentSettings = _getSourceSettings?.call();
    _threadCount = _safeSearchConcurrency(
      requested: session.batchSize > 0
          ? session.batchSize
          : currentSettings?.searchBatchSize ?? 16,
      maximum: session.batchSize > 0
          ? session.batchSize
          : currentSettings?.maxSearchConcurrent ?? _defaultMaxConcurrency,
    );
    if (_isE2eMode) {
      _threadCount = math.min(_threadCount, _e2eMaxSearchConcurrency);
    }
    _activeMaxBooksPerSource = math.max(
      0,
      session.maxBooksPerSource ?? currentSettings?.maxBooksPerSource ?? 0,
    );
    _activeSearchTimeoutSeconds = math.max(
      1,
      session.searchTimeoutSeconds ?? currentSettings?.searchTimeout ?? 30,
    );
    _resultBatchSize = math.max(
      1,
      session.resultBatchSize ?? currentSettings?.searchResultBatchSize ?? 20,
    );
    _searchResults = List.from(session.results);
    _clearDedupMap();
    for (final result in _searchResults) {
      _dedupMap[_buildDedupKey(result)] = result;
    }
    _matchedSourceCount = _countMatchedSources(_searchResults);
    _lastBatchMatchedSourceCount = _matchedSourceCount;

    try {
      await SourceEvidence.instance.load();
      final snapshot = await SearchCandidates.load(
        _currentSearchOptions,
        repository: _bookSourceRepository,
      );
      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) return;
      if (!snapshot.isCurrent) throw StateError('书源正在变化，请重新搜索');
      _enabledSourceCount = snapshot.enabledCount;
      final sourcesByUrl = {
        for (final source in snapshot.sources) source.bookSourceUrl: source,
      };
      final originalUrls = session.sourceUrls;
      final waveUrls = session.waveSourceUrls.isEmpty
          ? originalUrls
          : session.waveSourceUrls;
      final expectedFingerprints = session.sourceFingerprints;
      _scopeSourceUrls = List.of(originalUrls);
      _scopeSourceFingerprints = Map.of(expectedFingerprints);
      final changedOrMissingUrls = originalUrls.where((url) {
        final source = sourcesByUrl[url];
        final expected = expectedFingerprints[url];
        // A legacy snapshot without a request fingerprint cannot prove the
        // destination was approved. Keep its results, never issue a blind retry.
        return source == null ||
            expected != SearchCandidates.fingerprint(source);
      }).toSet();
      _unavailableSessionSourceUrls = changedOrMissingUrls;
      _waveSourceUrls = List.of(waveUrls);
      _allSearchableSources = originalUrls
          .map((url) => sourcesByUrl[url])
          .whereType<BookSource>()
          .where((source) => source.searchUrl?.isNotEmpty == true)
          .where(
            (source) => !changedOrMissingUrls.contains(source.bookSourceUrl),
          )
          .toList();
      _sourcesByUrl.addEntries(
        _allSearchableSources.map((s) => MapEntry(s.bookSourceUrl, s)),
      );
      _sourceNames
        ..clear()
        ..addEntries(
          _allSearchableSources.map(
            (source) => MapEntry(source.bookSourceUrl, source.bookSourceName),
          ),
        );
      _sourceNextPages
        ..clear()
        ..addAll(session.sourceNextPages)
        ..removeWhere((url, _) => !_sourcesByUrl.containsKey(url));
      _sourcePageFingerprints
        ..clear()
        ..addAll(session.sourcePageFingerprints);
      _sourcePageFingerprintHistory
        ..clear()
        ..addAll(
          session.sourcePageFingerprintHistory.map(
            (url, fingerprints) => MapEntry(url, Set.of(fingerprints)),
          ),
        );
      _sourceResultCounts
        ..clear()
        ..addAll(session.sourceResultCounts);
      _searchableSources = waveUrls
          .map((url) => sourcesByUrl[url])
          .whereType<BookSource>()
          .where((source) => source.searchUrl?.isNotEmpty == true)
          .where(
            (source) => !changedOrMissingUrls.contains(source.bookSourceUrl),
          )
          .where(
            (source) => !_processedSourceUrls.contains(source.bookSourceUrl),
          )
          .toList();
      if (changedOrMissingUrls.isNotEmpty) {
        _sessionNotice = '${changedOrMissingUrls.length} 个原书源已删除、停用搜索规则或规则已变化。';
      }
      _currentSourceIndex = 0;
      _totalSources = session.totalSourceCount;
      _completedSources = _processedSourceUrls.length;
      _hasMoreSources = _searchableSources.isNotEmpty;

      if (_searchableSources.isEmpty) {
        final pendingUrls = waveUrls
            .where((url) => !_processedSourceUrls.contains(url))
            .toSet();
        if (pendingUrls.isNotEmpty) {
          final reason = changedOrMissingUrls.isNotEmpty
              ? '原搜索中仍有未完成书源，但这些书源已删除、停用或规则已变化。'
              : '原搜索中仍有未完成书源，但这些书源已不存在或没有搜索规则。';
          _userFriendlyError = UserFriendlyError(
            type: ErrorType.unknown,
            title: '无法完整恢复搜索',
            message: reason,
            suggestion: '查看已保存结果后，重新开始搜索。',
            actions: const [ErrorAction.updateSource],
            icon: Icons.source,
          );
          _currentSession = session.copyWith(
            status: SearchSessionStatus.error,
            errorMessage: reason,
          );
          await _sessionRepository.saveSession(_currentSession!);
        } else {
          _currentSession = session.copyWith(
            status: SearchSessionStatus.completed,
          );
          await _sessionRepository.saveSession(_currentSession!);
          await _sessionRepository.setActiveSession(null);
        }
        _isPaused = false;
        _isSearching = false;
        _searchCancelToken = null;
        notifyListeners();
        return;
      }

      _sourceOutcomes.clear();
      _sourceStatus.clear();
      _searchIdCounter++;
      _currentSearchId =
          'search_${_searchIdCounter}_${DateTime.now().millisecondsSinceEpoch}';
      _countTotalSources = _searchableSources.length;
      _countSucceeded = 0;
      _countEmpty = 0;
      _countFailed = 0;
      _countTimedOut = 0;
      _countCancelled = 0;
      _countWebViewUnavailable = 0;
      _countRuleInvalid = 0;
      _searchStopwatch
        ..reset()
        ..start();
      _failureSubscription?.cancel();
      final searchId = _currentSearchId!;
      _failureSubscription = BookSourceService.searchFailures
          .where((event) => event.searchId == searchId)
          .listen(_onSourceFailure);

      final updatedSession = session.copyWith(
        status: SearchSessionStatus.running,
      );
      _currentSession = updatedSession;
      await _sessionRepository.saveSession(updatedSession);
      if (!_isCurrentSearch(searchGeneration, searchCancelToken)) {
        await _sessionRepository.deleteSession(session.id);
        return;
      }

      if (!snapshot.isCurrent) {
        _sessionNotice = '书源已变更，请重新确认搜索范围。';
        _currentSession = session;
        _isPaused = true;
        _endQueueCheck();
        return;
      }
      _lastBatchMatchedSourceCount = _matchedSourceCount;
      notifyListeners();
      AppLogger.instance.debug(
        '恢复搜索: ${session.keyword}, 从批次 ${session.currentBatchStart} 继续',
      );
      JsEngine.suspendRecycle();
      await _runCurrentSourceWave(
        searchGeneration: searchGeneration,
        cancelToken: searchCancelToken,
        onBatchFinished: () async {
          if (!_isCurrentSearch(searchGeneration, searchCancelToken)) return;
          final unresolvedChangedUrls = changedOrMissingUrls
              .intersection(waveUrls.toSet())
              .difference(_processedSourceUrls);
          final status = _hasMoreSources
              ? SearchSessionStatus.paused
              : unresolvedChangedUrls.isNotEmpty
              ? SearchSessionStatus.error
              : SearchSessionStatus.completed;
          final updated = _currentSession!.copyWith(
            status: status,
            results: List.of(_searchResults),
            completedSourceCount: _completedSources,
            totalSourceCount: _totalSources,
            currentBatchStart: _currentSourceIndex,
            progress: searchProgress,
            processedSourceUrls: Set.of(_processedSourceUrls),
            sourceUrls: List.of(_scopeSourceUrls),
            waveSourceUrls: List.of(_waveSourceUrls),
            sourceNextPages: Map.of(_sourceNextPages),
            sourcePageFingerprints: Map.of(_sourcePageFingerprints),
            sourcePageFingerprintHistory: {
              for (final entry in _sourcePageFingerprintHistory.entries)
                entry.key: Set.of(entry.value),
            },
            sourceResultCounts: Map.of(_sourceResultCounts),
            sourceFingerprints: Map.of(_scopeSourceFingerprints),
          );
          _currentSession = updated;
          await _sessionRepository.saveSession(updated);
          if (!_isCurrentSearch(searchGeneration, searchCancelToken)) {
            await _sessionRepository.deleteSession(updated.id);
            return;
          }
          if (!_hasMoreSources) {
            await _sessionRepository.setActiveSession(null);
          }
        },
      );
    } catch (error, stackTrace) {
      if (_isCurrentSearch(searchGeneration, searchCancelToken)) {
        AppLogger.instance.error('恢复搜索失败', error, stackTrace);
        _error = error.toString();
        _isPaused = false;
        _isSearching = false;
        _searchCancelToken = null;
        final sessionToSave = _currentSession;
        if (sessionToSave != null) {
          _currentSession = sessionToSave.copyWith(
            status: SearchSessionStatus.error,
            errorMessage: error.toString(),
          );
          await _sessionRepository.saveSession(_currentSession!);
        }
        notifyListeners();
      }
    }
  }

  /// 加载可恢复的搜索会话
  Future<SearchSession?> loadResumableSession() async {
    final generation = _searchGeneration;
    // Only recover a previous process on cold start. An intentional exit must
    // not race a pending delete or bring an even older snapshot back.
    if (generation != 0 && _currentSession == null) return null;
    await _sessionRepository.initialize();
    final session =
        await _sessionRepository.getResumableSession() ??
        await _sessionRepository.getLatestPausedSession();
    if (_searchGeneration != generation || _isSearching) return null;
    if (session != null) {
      _bookshelfGeneration++;
      _currentSession = session;
      _isPaused = session.canResume;
      _totalSources = session.totalSourceCount;
      _completedSources = session.completedSourceCount;
      _sortType =
          SortType.values
              .where((type) => type.name == session.sortType)
              .firstOrNull ??
          SortType.defaultOrder;
      _currentKeyword = session.keyword;
      _currentSearchOptions = session.options ?? const BookSearchOptions.all();
      _activePrecisionSearch = session.precisionSearch;
      _searchResults = List<SearchBook>.from(session.results);
      _clearDedupMap();
      for (final result in _searchResults) {
        _dedupMap[_buildDedupKey(result)] = result;
      }
      if (!session.canResume) {
        _sessionNotice = '旧搜索记录可以查看，但缺少安全恢复所需的范围和任务信息。';
      }
      notifyListeners();
    }
    return session;
  }

  /// 清除当前会话
  Future<void> clearCurrentSession() async {
    if (_currentSession != null) {
      await _sessionRepository.deleteSession(_currentSession!.id);
      _currentSession = null;
      _isPaused = false;
      notifyListeners();
    }
  }

  /// 流式并行搜索核心实现（对齐 Android flatMapMerge）
  ///
  /// 保持 [concurrency] 个并发请求持续运行，一个完成立即发起下一个
  /// 每个书源完成后立即通知 UI 更新
  Future<void> _searchParallel({
    required String keyword,
    required int concurrency,
    required Duration timeout,
    required bool pauseAfterResultBatch,
    String? searchId,
    required int searchGeneration,
  }) async {
    if (_searchableSources.isEmpty) return;

    final cancelToken = _searchCancelToken;
    bool isCurrentSearch() => _isCurrentSearch(searchGeneration, cancelToken);
    final maxBooksPerSource = _activeMaxBooksPerSource;

    // 活跃任务集合
    final activeTasks = <Future<void>>[];
    var activeJsHeavyTasks = 0;
    var batchLimitReached = false;
    // 完成标记
    final completer = Completer<void>();
    // 跟踪已启动的书源 URL，用于在取消时标记未结算的书源
    final launchedSourceUrls = <String>{};

    // 搜索单个书源
    Future<void> searchSource(BookSource source) async {
      _performPendingJsEngineRecycleIfNeeded(source);
      _sourceStatus[source.bookSourceUrl] = false;
      launchedSourceUrls.add(source.bookSourceUrl);
      final sourceCancelToken = CancelToken();
      void cancelSource(String reason) {
        if (!sourceCancelToken.isCancelled) {
          sourceCancelToken.cancel(reason);
        }
      }

      try {
        if (!isCurrentSearch()) {
          cancelSource('search cancelled before source started');
          return;
        }

        final previousSourceResultCount =
            _sourceResultCounts[source.bookSourceUrl] ?? 0;
        if (maxBooksPerSource > 0 &&
            previousSourceResultCount >= maxBooksPerSource) {
          // A restored or malformed snapshot can retain a page after reaching
          // the cap. Complete it locally; maxResults == 0 means unlimited to
          // the service and must never be used for this exhausted case.
          _resultsMayBeLimited = true;
          _sourceNextPages.remove(source.bookSourceUrl);
          return;
        }
        final remainingSourceResultLimit = maxBooksPerSource > 0
            ? math.max(0, maxBooksPerSource - previousSourceResultCount)
            : 0;

        final upstreamCancel = cancelToken?.whenCancel.then((error) {
          cancelSource(error.error?.toString() ?? 'search cancelled');
        });
        unawaited(upstreamCancel ?? Future<void>.value());

        final searchFuture = _bookSourceService.searchBook(
          source,
          keyword,
          page: _sourceNextPages[source.bookSourceUrl] ?? _currentPage,
          timeout: timeout,
          cancelToken: sourceCancelToken,
          maxResults: remainingSourceResultLimit,
          searchId: searchId,
        );

        // BookSourceService owns the per-source deadline and waits for the
        // cancelled engine work to release its resources before returning.
        // A second timeout here could release a scheduler slot while that
        // underlying work is still active.
        final searchBooks = await searchFuture;

        if (!isCurrentSearch()) {
          return;
        }

        final requestedPage =
            _sourceNextPages[source.bookSourceUrl] ?? _currentPage;
        final sourceOutcome = _sourceOutcomes[source.bookSourceUrl];
        if (!_isFailedSourceOutcome(sourceOutcome) &&
            sourceOutcome != BookSourceSearchOutcomeType.needsLogin &&
            sourceOutcome != BookSourceSearchOutcomeType.cancelled) {
          SourceEvidence.instance.recordSearch(
            source,
            searchBooks.map((book) => book.bookUrl),
          );
        }
        if (_isFailedSourceOutcome(sourceOutcome) ||
            sourceOutcome == BookSourceSearchOutcomeType.needsLogin) {
          // Failed pages keep their page number so the retry action can repeat
          // the same request instead of silently advancing or exhausting it.
          _sourceNextPages[source.bookSourceUrl] = requestedPage;
        } else if (searchBooks.isEmpty) {
          _sourceNextPages.remove(source.bookSourceUrl);
        } else {
          final fingerprint = _fingerprintSearchResults(searchBooks);
          final fingerprintHistory = _sourcePageFingerprintHistory.putIfAbsent(
            source.bookSourceUrl,
            () => <String>{},
          );
          if (fingerprintHistory.contains(fingerprint)) {
            // Some sources ignore or cycle their page parameter. Remember all
            // seen pages so A -> B -> A also terminates.
            _sourceNextPages.remove(source.bookSourceUrl);
          } else {
            fingerprintHistory.add(fingerprint);
            _sourcePageFingerprints[source.bookSourceUrl] = fingerprint;
            final cumulativeResultCount =
                previousSourceResultCount + searchBooks.length;
            _sourceResultCounts[source.bookSourceUrl] = cumulativeResultCount;
            if (maxBooksPerSource > 0 &&
                cumulativeResultCount >= maxBooksPerSource) {
              _resultsMayBeLimited = true;
              _sourceNextPages.remove(source.bookSourceUrl);
            } else {
              _sourceNextPages[source.bookSourceUrl] = requestedPage + 1;
            }
          }
        }

        // The keyword mode is captured when the search starts, so a settings
        // toggle cannot change the semantics halfway through a source batch.
        final List<SearchBook> filteredBooks;
        if (_precisionSearch) {
          final normalizedKeyword = keyword.trim().toLowerCase();
          filteredBooks = searchBooks.where((book) {
            final normalizedName = book.name.trim().toLowerCase();
            final normalizedAuthor = book.author.trim().toLowerCase();
            return normalizedName.contains(normalizedKeyword) ||
                normalizedAuthor.contains(normalizedKeyword);
          }).toList();
        } else {
          filteredBooks = searchBooks;
        }

        if (filteredBooks.isNotEmpty) {
          if (!isCurrentSearch()) return;
          _mergeResults(
            filteredBooks.map((book) {
              final candidates = {
                for (final candidate in book.sourceCandidates)
                  candidate.sourceUrl: candidate,
              };
              candidates[source.bookSourceUrl] = BookSourceCandidate(
                sourceUrl: source.bookSourceUrl,
                sourceName: source.bookSourceName,
                bookUrl: book.bookUrl,
                tocUrl: book.tocUrl,
                variable: book.variable,
                latestChapterTitle: book.latestChapterTitle,
                latestChapterTime: book.latestChapterTime,
                type: book.type,
              );
              return book.copyWith(
                origin: source.bookSourceUrl,
                originName: source.bookSourceName,
                origins: {...book.origins, source.bookSourceUrl},
                sourceCandidates: candidates.values.toList(growable: false),
              );
            }).toList(),
          );
          _markSourceSucceeded(source.bookSourceUrl);
          _matchedSourceCount++;
        } else {
          if (!isCurrentSearch()) return;
          if (_sourceOutcomes[source.bookSourceUrl] == null) {
            _markSourceEmpty(source.bookSourceUrl);
          }
        }

        if (isCurrentSearch()) {
          _sourceStatus[source.bookSourceUrl] = true;
        }
      } on NeedsLoginException {
        if (isCurrentSearch()) {
          // 聚合搜索只记录该书源的认证失败，不触发交互式登录流程。
          // 搜索/换源属于后台批处理，弹窗会中断其他书源并破坏搜索体验。
          _markSourceNeedsLogin(source.bookSourceUrl);

          _sourceStatus[source.bookSourceUrl] = true;
        }
      } catch (e) {
        if (isCurrentSearch()) {
          _sourceStatus[source.bookSourceUrl] = true;
          if (!_sourceOutcomes.containsKey(source.bookSourceUrl)) {
            _sourceOutcomes[source.bookSourceUrl] =
                BookSourceSearchOutcomeType.failed;
            _countFailed++;
          }
        }
      } finally {
        cancelSource('source search finished');
        if (isCurrentSearch() && _isSearching) {
          final outcome = _sourceOutcomes[source.bookSourceUrl];
          final reason = switch (outcome) {
            BookSourceSearchOutcomeType.needsLogin => '需登录',
            BookSourceSearchOutcomeType.timedOut => '请求超时',
            BookSourceSearchOutcomeType.ruleInvalid => '解析失败',
            BookSourceSearchOutcomeType.failed ||
            BookSourceSearchOutcomeType.webViewUnavailable => '请求失败',
            _ => null,
          };
          if (reason != null) {
            SourceEvidence.instance.recordSearch(
              source,
              const [],
              failure: reason,
            );
          }
          if (!_isFailedSourceOutcome(outcome) &&
              outcome != BookSourceSearchOutcomeType.cancelled) {
            _processedSourceUrls.add(source.bookSourceUrl);
          }
          if (_isFailedSourceOutcome(outcome)) {
            _sourceNextPages.putIfAbsent(
              source.bookSourceUrl,
              () => _currentPage,
            );
          }
          _sourceStatus[source.bookSourceUrl] = true;
          _completedSources++;
          if (_isE2eMode &&
              (_completedSources == 1 ||
                  _completedSources % 100 == 0 ||
                  _completedSources == _totalSources)) {
            AppLogger.instance.info(
              '[BookSearchProvider][E2E] progress $_completedSources/$_totalSources',
            );
          }
          notifyListeners();
        }

        _scheduleJsEngineRecycleAfterSource(source);
      }
    }

    int? nextLaunchableSourceIndex() {
      if (_currentSourceIndex >= _searchableSources.length) {
        return null;
      }

      final nextSource = _searchableSources[_currentSourceIndex];
      if (!_isJsHeavySearchSource(nextSource) ||
          activeJsHeavyTasks < _jsHeavyMaxSearchConcurrency) {
        return _currentSourceIndex;
      }

      // 当前队首是 JS-heavy 且已有 JS 解析在跑时，继续让后面的普通书源
      // 发起网络搜索，避免把整条搜索队列退化成单线程。
      for (
        var index = _currentSourceIndex + 1;
        index < _searchableSources.length;
        index++
      ) {
        if (!_isJsHeavySearchSource(_searchableSources[index])) {
          return index;
        }
      }

      return null;
    }

    // 启动下一个任务（如果有）
    void startNextTask() {
      // 并发安全检查：确保搜索未被取消
      if (!isCurrentSearch()) return;
      if (!_isSearching) return;
      final launchIndex = nextLaunchableSourceIndex();
      if (launchIndex == null) return;
      // 防御性边界检查：确保索引在并发回调链中仍然有效
      if (launchIndex >= _searchableSources.length ||
          _currentSourceIndex >= _searchableSources.length) {
        return;
      }

      // 检查是否达到命中书源数量限制
      final newMatchedSources =
          _matchedSourceCount - _lastBatchMatchedSourceCount;
      if (pauseAfterResultBatch && newMatchedSources >= _resultBatchSize) {
        batchLimitReached = true;
        // Stop launching work, then let every in-flight source settle before
        // returning so its results are not invalidated by batch cleanup.
        if (activeTasks.isEmpty && !completer.isCompleted) {
          completer.complete();
        }
        return;
      }

      BookSource source;
      if (launchIndex == _currentSourceIndex) {
        source = _searchableSources[_currentSourceIndex];
      } else if (launchIndex < _searchableSources.length) {
        source = _searchableSources.removeAt(launchIndex);
        _searchableSources.insert(_currentSourceIndex, source);
      } else {
        return;
      }
      _currentSourceIndex++;
      final isJsHeavySource = _isJsHeavySearchSource(source);
      if (isJsHeavySource) {
        activeJsHeavyTasks++;
      }

      late final Future<void> task;
      task = searchSource(source).whenComplete(() {
        activeTasks.remove(task);
        if (isJsHeavySource) {
          activeJsHeavyTasks--;
        }
        if (!isCurrentSearch()) {
          if (activeTasks.isEmpty && !completer.isCompleted) {
            completer.complete();
          }
          return;
        }
        startNextTask();

        // 检查是否全部完成，或已停止且没有运行中的任务。
        if (activeTasks.isEmpty &&
            (batchLimitReached ||
                !_isSearching ||
                _currentSourceIndex >= _searchableSources.length)) {
          if (!completer.isCompleted) {
            completer.complete();
          }
        }
      });

      activeTasks.add(task);
    }

    // 初始启动 concurrency 个任务
    for (
      int i = 0;
      i < concurrency && _currentSourceIndex < _searchableSources.length;
      i++
    ) {
      startNextTask();
    }

    _hasMoreSources = _currentSourceIndex < _searchableSources.length;

    // 等待所有任务完成或暂停
    // 注意：只等待 completer.future，因为 completer 会在以下情况被完成：
    // 1. 所有任务完成且没有更多书源（第 654-658 行）
    // 2. 达到批次结果数量限制时暂停（第 640-642 行）
    // 不要使用 Future.wait(activeTasks)，因为 activeTasks 会动态增长
    if (activeTasks.isNotEmpty) {
      await completer.future;
    }

    // 标记已启动但未结算的书源为已取消
    // 当用户停止/暂停/重置搜索时，master cancel token 会触发所有
    // 已启动的 per-source cancel token，但这些书源不会通过
    // _markSourceSucceeded/_markSourceEmpty/_onSourceFailure 结算。
    // 在此处统一标记为 cancelled，确保 _emitSearchSummary 计数准确。
    if (!isCurrentSearch()) {
      return;
    }

    for (final sourceUrl in launchedSourceUrls) {
      if (!_sourceOutcomes.containsKey(sourceUrl)) {
        _sourceOutcomes[sourceUrl] = BookSourceSearchOutcomeType.cancelled;
        _countCancelled++;
      }
    }

    _hasMoreSources = _currentSourceIndex < _searchableSources.length;
  }

  String _fingerprintSearchResults(List<SearchBook> books) {
    final identities =
        books
            .map(
              (book) => '${book.bookUrl}\u0000${book.name}\u0000${book.author}',
            )
            .toList()
          ..sort();
    return sha256.convert(utf8.encode(identities.join('\n'))).toString();
  }

  // A continuation uses only unchanged members of the original queue, never
  // new members of a group. Keep already displayed rows in their current order.
  Future<bool> _refreshQueue(int generation, CancelToken token) async {
    _isSearching = true;
    notifyListeners();
    try {
      final snapshot = await SearchCandidates.load(
        _currentSearchOptions,
        repository: _bookSourceRepository,
      );
      if (!_isCurrentSearch(generation, token)) return false;
      if (!snapshot.isCurrent) throw StateError('书源正在变化');
      final current = {
        for (final source in snapshot.sources) source.bookSourceUrl: source,
      };
      final removed = <String>{};
      for (final source in _allSearchableSources) {
        final url = source.bookSourceUrl;
        final updated = current[url];
        final expected = _scopeSourceFingerprints[url];
        if (updated == null ||
            expected != SearchCandidates.fingerprint(updated)) {
          removed.add(url);
          _sourceNextPages.remove(url);
          _sourcesByUrl.remove(url);
          _sourceOutcomes.remove(url);
          _sourceStatus.remove(url);
        } else {
          _sourcesByUrl[url] = updated;
          _sourceNames[url] = updated.bookSourceName;
        }
      }
      if (removed.isNotEmpty) {
        _unavailableSessionSourceUrls.addAll(removed);
        _sessionNotice =
            '${_unavailableSessionSourceUrls.length} 个原书源已移除、停用或变化，未再请求。请重新搜索以使用新配置。';
        _readability.clear();
      }
      _allSearchableSources = _sourcesByUrl.values.toList();
      // Sources earlier than the cursor have completed (including failures);
      // never replay them merely because they are eligible for explicit retry.
      _searchableSources = [
        for (final old in _searchableSources.skip(_currentSourceIndex))
          ?_sourcesByUrl[old.bookSourceUrl],
      ];
      _currentSourceIndex = 0;
      _hasMoreSources = _searchableSources.isNotEmpty;
      return true;
    } catch (error, stackTrace) {
      if (_isCurrentSearch(generation, token)) {
        AppLogger.instance.error('核对剩余书源失败', error, stackTrace);
        _sessionNotice = '无法核对剩余书源，本次未发送请求，请重试。';
        _endQueueCheck();
      }
      return false;
    }
  }

  void _endQueueCheck() {
    _isSearching = false;
    _searchCancelToken = null;
    _scrollPaginationEnabled = false;
    notifyListeners();
  }

  /// 执行当前批次的书源搜索（兼容旧代码，内部调用流式并行）
  Future<void> _searchCurrentBatch(
    String keyword, {
    bool pauseAfterResultBatch = true,
    String? searchId,
    required int searchGeneration,
  }) async {
    await _searchParallel(
      keyword: keyword,
      concurrency: math.max(1, _threadCount),
      timeout: Duration(seconds: math.max(1, _activeSearchTimeoutSeconds)),
      pauseAfterResultBatch: pauseAfterResultBatch,
      searchId: searchId,
      searchGeneration: searchGeneration,
    );
  }

  Future<void> _runCurrentSourceWave({
    required int searchGeneration,
    required CancelToken cancelToken,
    Future<void> Function()? onBatchFinished,
  }) async {
    Future<void>? ownedBatchFuture;
    try {
      ownedBatchFuture = _searchCurrentBatch(
        _currentKeyword,
        searchId: _currentSearchId,
        searchGeneration: searchGeneration,
      );
      _activeBatchFuture = ownedBatchFuture;
      await ownedBatchFuture;
      if (identical(_activeBatchFuture, ownedBatchFuture)) {
        _activeBatchFuture = null;
      }
      if (!_isCurrentSearch(searchGeneration, cancelToken)) return;

      await onBatchFinished?.call();
      if (!_isCurrentSearch(searchGeneration, cancelToken)) return;

      if (!_hasMoreSources) {
        _finalizeSearch(_currentKeyword, cancelled: false);
        if (_searchResults.isEmpty) {
          _setNoResultsMessage();
        }
      }
    } on NeedsLoginException catch (error) {
      if (_isCurrentSearch(searchGeneration, cancelToken)) {
        _error = '需要登录: ${error.message}';
        _emptyStateType = EmptyStateType.error;
        _finalizeSearch(_currentKeyword, cancelled: true);
      }
    } catch (error) {
      if (_isCurrentSearch(searchGeneration, cancelToken) &&
          !_isExpectedCancelError(error)) {
        _error = error.toString();
        _emptyStateType = EmptyStateType.error;
        _finalizeSearch(_currentKeyword, cancelled: true);
      }
    } finally {
      if (ownedBatchFuture != null &&
          identical(_activeBatchFuture, ownedBatchFuture)) {
        _activeBatchFuture = null;
      }
      // A superseded wave still releases the recycle hold it acquired.
      JsEngine.resumeRecycle();
      if (_isCurrentSearch(searchGeneration, cancelToken)) {
        _sortSearchResults();
        _searchCancelToken = null;
        _isSearching = false;
        _scrollPaginationEnabled = true;
        notifyListeners();
      }
    }
  }

  void _prepareNewSourceWave(List<BookSource> sources) {
    _searchableSources = List<BookSource>.from(sources);
    _waveSourceUrls = sources
        .map((source) => source.bookSourceUrl)
        .toList(growable: false);
    _currentSourceIndex = 0;
    _completedSources = 0;
    _totalSources = _searchableSources.length;
    _hasMoreSources = _searchableSources.isNotEmpty;
    _processedSourceUrls.clear();
    _matchedSourceCount = _countMatchedSources(_searchResults);
    _lastBatchMatchedSourceCount = _matchedSourceCount;
    for (final source in sources) {
      _sourceStatus.remove(source.bookSourceUrl);
      _sourceOutcomes.remove(source.bookSourceUrl);
      _sourceNames[source.bookSourceUrl] = source.bookSourceName;
    }

    _currentPage = sources
        .map((source) => _sourceNextPages[source.bookSourceUrl] ?? 1)
        .reduce((first, next) => first < next ? first : next);

    _searchIdCounter++;
    _currentSearchId =
        'search_${_searchIdCounter}_${DateTime.now().millisecondsSinceEpoch}';
    _searchStopwatch
      ..reset()
      ..start();
    _countTotalSources = sources.length;
    _countSucceeded = 0;
    _countEmpty = 0;
    _countFailed = 0;
    _countTimedOut = 0;
    _countCancelled = 0;
    _countWebViewUnavailable = 0;
    _countRuleInvalid = 0;

    _failureSubscription?.cancel();
    final searchId = _currentSearchId!;
    _failureSubscription = BookSourceService.searchFailures
        .where((event) => event.searchId == searchId)
        .listen(_onSourceFailure);
  }

  /// 加载下一批书源的搜索结果
  Future<void> loadMoreSources() async {
    if (_isPaused ||
        _isSearching ||
        !_hasMoreSources ||
        _currentKeyword.isEmpty) {
      return;
    }

    final searchGeneration = ++_searchGeneration;
    final searchCancelToken = CancelToken();
    _searchCancelToken = searchCancelToken;
    if (!await _refreshQueue(searchGeneration, searchCancelToken) ||
        !_isCurrentSearch(searchGeneration, searchCancelToken)) {
      return;
    }
    if (!_hasMoreSources) {
      _endQueueCheck();
      return;
    }
    JsEngine.suspendRecycle();
    _error = null;
    _userFriendlyError = null;
    _emptyStateType = null;
    _needsLoginException = null;
    notifyListeners();
    // Re-subscribe to failure events if subscription was cancelled by finalize
    if (_failureSubscription == null && _currentSearchId != null) {
      _failureSubscription = BookSourceService.searchFailures
          .where((event) => event.searchId == _currentSearchId)
          .listen(_onSourceFailure);
    }

    // 记录加载前累计命中的书源数量
    _lastBatchMatchedSourceCount = _matchedSourceCount;
    await _runCurrentSourceWave(
      searchGeneration: searchGeneration,
      cancelToken: searchCancelToken,
    );
  }

  /// 去重搜索结果
  ///
  /// 对齐Android原版设计：相同书籍（书名+作者）合并到一条记录，
  /// 所有书源URL存入 `origins` 集合，用于显示书源数量和换源功能。
  List<SearchBook> _deduplicateResults(List<SearchBook> results) {
    final bookMap = <String, SearchBook>{};

    for (final result in results) {
      final normalizedBook = result.origins.isEmpty
          ? result.copyWith(origins: {result.origin})
          : result;
      final key = _buildDedupKey(normalizedBook);

      if (bookMap.containsKey(key)) {
        final existing = bookMap[key]!;
        bookMap[key] = existing.mergeOrigins(normalizedBook);
      } else {
        bookMap[key] = normalizedBook;
      }
    }

    return bookMap.values.toList();
  }

  /// 去重映射表最大容量，防止大量书源返回海量结果时 OOM。
  /// 2000 条对于任何现实搜索场景都绰绰有余。
  static const int _maxDedupMapSize = 2000;

  /// 将新增结果实时合并到 `_searchResults`，保证聚合和去重同步进行
  ///
  /// 优化：使用持久的 `_dedupMap` 增量更新，避免每次重建整张映射表
  /// 时间复杂度：O(m)，其中 m 是 newResults 的长度
  void _mergeResults(List<SearchBook> newResults) {
    if (newResults.isEmpty) {
      return;
    }

    bool hasChanges = false;

    // 增量处理新结果，直接操作 _dedupMap
    for (final result in newResults) {
      final normalizedResult = result.origins.isEmpty
          ? result.copyWith(origins: {result.origin})
          : result;
      final key = _buildDedupKey(normalizedResult);

      if (_dedupMap.containsKey(key)) {
        // 合并书源
        _readability.remove(_dedupMap[key]);
        _dedupMap[key] = _dedupMap[key]!.mergeOrigins(normalizedResult);
      } else if (_dedupMap.length < _maxDedupMapSize) {
        // 新书籍（未达容量上限）
        _dedupMap[key] = normalizedResult;
      } else {
        // 超过容量上限，跳过新条目但继续处理已有 key 的合并
        _dedupCapacityReached = true;
        continue;
      }
      hasChanges = true;
    }

    // 仅在有变化时重建列表
    if (hasChanges) {
      if (_keepResultOrder) {
        final remaining = Map.of(_dedupMap);
        _searchResults = [
          for (final existing in _searchResults)
            remaining.remove(_buildDedupKey(existing)) ?? existing,
          ...remaining.values,
        ];
      } else {
        _searchResults = _dedupMap.values.toList();
        _sortSearchResults();
      }
    }
  }

  /// 清空去重映射表（在新搜索开始时调用）
  void _clearDedupMap() {
    _dedupMap.clear();
    _readability.clear();
    _sourcesByUrl.clear();
  }

  bool _isCurrentSearch(int generation, CancelToken? cancelToken) {
    return generation == _searchGeneration &&
        identical(cancelToken, _searchCancelToken) &&
        cancelToken?.isCancelled != true;
  }

  int _countMatchedSources(Iterable<SearchBook> results) {
    final matchedSourceUrls = <String>{};

    for (final result in results) {
      if (result.origins.isNotEmpty) {
        matchedSourceUrls.addAll(result.origins);
      } else if (result.origin.isNotEmpty) {
        matchedSourceUrls.add(result.origin);
      }
    }

    return matchedSourceUrls.length;
  }

  /// 构建用于去重的键，兼容作者缺失及多语种情况
  String _buildDedupKey(SearchBook book) {
    final typePrefix = '${book.type}:';
    final normalizedName = _normalizeKeyPart(book.name);
    final normalizedAuthor = _normalizeKeyPart(book.author);

    if (normalizedName.isEmpty || normalizedAuthor.isEmpty) {
      return '$typePrefix${book.origin}\u0000${book.bookUrl}';
    }

    return '$typePrefix$normalizedName-$normalizedAuthor';
  }

  /// 统一去重键的各个组成部分：大小写、空格、全角/半角与标点
  String _normalizeKeyPart(String? raw) {
    if (raw == null) {
      return '';
    }

    var text = raw.trim();
    if (text.isEmpty) {
      return '';
    }

    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (rune == 0x3000) {
        // 全角空格直接跳过
        continue;
      }

      if (rune >= 0xFF01 && rune <= 0xFF5E) {
        // 全角符号转换为半角
        buffer.writeCharCode(rune - 0xFEE0);
      } else {
        buffer.writeCharCode(rune);
      }
    }

    final halfWidth = buffer.toString().toLowerCase();
    final noSpace = halfWidth.replaceAll(RegExp(r'\s+'), '');
    return noSpace.replaceAll(_punctuationNormalizeRegExp, '');
  }

  /// 排序搜索结果（公开方法）
  void sortResults(SortType type) {
    _sortType = type;
    _readability.clear();
    _sortSearchResults(explicit: true);
    if (_isPaused && _currentSession != null) {
      _currentSession = _currentSession!.copyWith(
        sortType: type.name,
        results: List.of(_searchResults),
      );
      unawaited(_sessionRepository.saveSession(_currentSession!));
    }
    notifyListeners();
  }

  void _sortSearchResults({bool explicit = false}) {
    if (_keepResultOrder && !explicit) return;
    final sortType = _sortType;
    switch (sortType) {
      case SortType.byName:
        _searchResults.sort((a, b) => _compareStable(a.name, b.name, a, b));
        break;
      case SortType.byAuthor:
        _searchResults.sort((a, b) => _compareStable(a.author, b.author, a, b));
        break;
      case SortType.bySource:
        _searchResults.sort(
          (a, b) => _compareStable(a.originName, b.originName, a, b),
        );
        break;
      case SortType.byLatest:
        _searchResults.sort((a, b) {
          final aLatest = a.latestChapterSortTime;
          final bLatest = b.latestChapterSortTime;
          if (aLatest == bLatest) return _compareStable('', '', a, b);
          if (aLatest == null) return 1;
          if (bLatest == null) return -1;
          return bLatest.compareTo(aLatest);
        });
        break;
      case SortType.defaultOrder:
        _searchResults.sort(_compareDefaultResults);
        break;
    }
  }

  int _compareDefaultResults(SearchBook first, SearchBook second) {
    final keyword = _currentKeyword.toLowerCase();
    int tier(SearchBook book) {
      final name = book.name.trim().toLowerCase();
      final author = book.author.trim().toLowerCase();
      if (name == keyword) return 3;
      if (author == keyword) return 2;
      return name.contains(keyword) || author.contains(keyword) ? 1 : 0;
    }

    final accuracy = tier(second).compareTo(tier(first));
    if (accuracy != 0) return accuracy;
    final readability = _rank(second).compareTo(_rank(first));
    if (readability != 0) return readability;
    final relevance = _calculateRelevanceScore(
      second,
      _currentKeyword,
    ).compareTo(_calculateRelevanceScore(first, _currentKeyword));
    return relevance != 0 ? relevance : _compareStable('', '', first, second);
  }

  int _compareStable(
    String firstPrimary,
    String secondPrimary,
    SearchBook first,
    SearchBook second,
  ) {
    final primary = firstPrimary.compareTo(secondPrimary);
    if (primary != 0) return primary;
    final name = first.name.compareTo(second.name);
    if (name != 0) return name;
    final author = first.author.compareTo(second.author);
    if (author != 0) return author;
    final source = first.origin.compareTo(second.origin);
    if (source != 0) return source;
    return first.bookUrl.compareTo(second.bookUrl);
  }

  /// 搜索更多结果（下一页）。每个仍有下一页的来源都走同一调度与聚合链。
  Future<void> searchMore() async {
    if (_isPaused ||
        _isSearching ||
        _hasMoreSources ||
        _currentKeyword.isEmpty) {
      return;
    }
    if (_isStopped || !hasMorePages) return;
    await _continueWave(retry: false);
  }

  /// 重试最近一次搜索中失败的书源，并重复原失败页。
  Future<void> retryFailedSources() async {
    if (_isPaused || _isSearching || _isStopped || _currentKeyword.isEmpty) {
      return;
    }
    if (_hasMoreSources || retryableSourceCount == 0) return;
    await _continueWave(retry: true);
  }

  Future<void> _continueWave({required bool retry}) async {
    final generation = ++_searchGeneration;
    final cancelToken = CancelToken();
    _searchCancelToken = cancelToken;
    if (!await _refreshQueue(generation, cancelToken) ||
        !_isCurrentSearch(generation, cancelToken)) {
      return;
    }
    final sources = _allSearchableSources.where((source) {
      final url = source.bookSourceUrl;
      if (!retry) {
        return _sourceNextPages.containsKey(url) && _canAdvanceSourcePage(url);
      }
      final outcome = _sourceOutcomes[url];
      return _isFailedSourceOutcome(outcome) ||
          outcome == BookSourceSearchOutcomeType.needsLogin;
    }).toList();
    if (sources.isEmpty) {
      _endQueueCheck();
      return;
    }
    _prepareNewSourceWave(sources);
    _isSearching = true;
    _error = null;
    _userFriendlyError = null;
    _emptyStateType = null;
    _needsLoginException = null;
    JsEngine.suspendRecycle();
    notifyListeners();
    await _runCurrentSourceWave(
      searchGeneration: generation,
      cancelToken: cancelToken,
    );
  }

  /// 获取书籍详细信息
  Future<SearchBook?> getBookDetail(SearchBook result) async => result;

  /// 按分类筛选结果
  List<SearchBook> filterByCategory(String? category) {
    if (category == null || category.isEmpty) {
      return _searchResults;
    }

    return _searchResults.where((result) {
      return result.kind?.contains(category) == true;
    }).toList();
  }

  /// 按书源筛选结果
  List<SearchBook> filterBySource(BookSource? source) {
    if (source == null) {
      return _searchResults;
    }

    return _searchResults.where((result) {
      return result.origin == source.bookSourceUrl;
    }).toList();
  }

  /// 加载搜索历史
  Future<void> loadSearchHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _searchHistory = prefs.getStringList(_historyKey) ?? [];
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('加载搜索历史失败: $e');
    }
  }

  /// 添加到搜索历史（SharedPreferences + SQLite 双写）
  Future<void> addToHistory(String keyword) async {
    if (keyword.trim().isEmpty) return;

    try {
      _searchHistory.remove(keyword);
      _searchHistory.insert(0, keyword);
      if (_searchHistory.length > _maxHistoryCount) {
        _searchHistory.removeRange(_maxHistoryCount, _searchHistory.length);
      }

      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_historyKey, _searchHistory);

      // 同步写入 SQLite（用于分析和热门关键词）
      _searchRepository
          .recordSearch(keyword)
          .then(
            (_) {},
            onError: (e) => AppLogger.instance.debug('记录搜索到SQLite失败: $e'),
          );

      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('保存搜索历史失败: $e');
    }
  }

  /// 从搜索历史中移除
  Future<void> removeFromHistory(String keyword) async {
    try {
      _searchHistory.remove(keyword);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_historyKey, _searchHistory);

      // 同步删除 SQLite 中的记录
      _searchRepository
          .deleteKeyword(keyword)
          .then(
            (_) {},
            onError: (e) => AppLogger.instance.debug('从SQLite删除搜索历史失败: $e'),
          );

      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('移除搜索历史失败: $e');
    }
  }

  /// 清除搜索历史（SharedPreferences + SQLite 双清）
  Future<void> clearHistory() async {
    try {
      _searchHistory.clear();

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyKey);

      // 同步清除 SQLite 中的历史记录
      _searchRepository
          .clearOldKeywords(days: 0)
          .then(
            (_) {},
            onError: (e) => AppLogger.instance.debug('清除SQLite搜索历史失败: $e'),
          );

      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('清除搜索历史失败: $e');
    }
  }

  /// 清除搜索结果
  void clearSearchResults() {
    resetSearchViewState();
  }

  /// 清除错误信息
  void clearError() {
    _error = null;
    _userFriendlyError = null;
    _emptyStateType = null;
    _needsLoginException = null;
    notifyListeners();
  }

  /// Search scope selector sources, including disabled entries that can be
  /// explicitly tested as a single source.
  Future<List<BookSourcePart>> getAvailableSearchSources() =>
      _bookSourceRepository.getSearchSourceParts();

  /// 重新搜索
  Future<void> retrySearch() async {
    if (_currentKeyword.isNotEmpty) {
      await searchBooksWithOptions(
        _currentKeyword,
        options: _currentSearchOptions,
      );
    }
  }

  /// 获取搜索统计信息
  SearchStats getSearchStats() {
    final sourceStats = <String, int>{};

    for (final result in _searchResults) {
      final sourceName = result.originName;
      sourceStats[sourceName] = (sourceStats[sourceName] ?? 0) + 1;
    }

    return SearchStats(
      totalResults: _searchResults.length,
      sourceCount: _enabledSourceCount,
      sourceStats: sourceStats,
      keyword: _currentKeyword,
    );
  }

  // ── Search aggregation helpers ───────────────────────────────────────

  /// Compute a SHA-256 digest of [keyword] truncated to 12 hex characters.
  String _keywordDigest(String keyword) {
    final bytes = utf8.encode(keyword);
    final hash = sha256.convert(bytes);
    return hash.toString().substring(0, 12);
  }

  /// True when [error] is a user-initiated or system-level expected
  /// cancellation that SHOULD NOT set error state or empty-state error.
  ///
  /// Reads from [DioException.error] first (where Dio 5.9.2 stores
  /// [CancelToken.cancel] reason), then falls back to [DioException.message].
  bool _isExpectedCancelError(Object error) {
    if (error is DioException && error.type == DioExceptionType.cancel) {
      final msg = error.error?.toString() ?? error.message ?? '';
      if (msg == 'source search timeout') return false;
      if (msg == 'reset search view state') return true;
      if (msg == 'user stopped search') return true;
      if (msg == 'user paused search') return true;
      if (msg.startsWith('user ') || msg.startsWith('reset ')) return true;
      return true;
    }
    return false;
  }

  /// Callback for [BookSourceService.searchFailures] stream.
  ///
  /// Updates the per-source outcome map and counters at most once per source.
  void _onSourceFailure(BookSourceSearchFailure event) {
    final sourceUrl = event.sourceUrl;
    if (_sourceOutcomes.containsKey(sourceUrl)) return;

    _sourceOutcomes[sourceUrl] = event.type;
    switch (event.type) {
      case BookSourceSearchOutcomeType.timedOut:
        _countTimedOut++;
      case BookSourceSearchOutcomeType.webViewUnavailable:
        _countWebViewUnavailable++;
      case BookSourceSearchOutcomeType.ruleInvalid:
        _countRuleInvalid++;
      case BookSourceSearchOutcomeType.cancelled:
        _countCancelled++;
      case BookSourceSearchOutcomeType.failed:
        _countFailed++;
      case BookSourceSearchOutcomeType.needsLogin:
      case BookSourceSearchOutcomeType.empty:
      case BookSourceSearchOutcomeType.success:
        break;
    }
  }

  /// Count sources that returned results as succeeded.
  void _markSourceSucceeded(String sourceUrl) {
    if (!_sourceOutcomes.containsKey(sourceUrl)) {
      _sourceOutcomes[sourceUrl] = BookSourceSearchOutcomeType.success;
      _countSucceeded++;
    }
  }

  /// Count sources that returned no results as empty.
  void _markSourceEmpty(String sourceUrl) {
    if (!_sourceOutcomes.containsKey(sourceUrl)) {
      _sourceOutcomes[sourceUrl] = BookSourceSearchOutcomeType.empty;
      _countEmpty++;
    }
  }

  /// Record a source that requires login without incrementing a counter.
  void _markSourceNeedsLogin(String sourceUrl) {
    if (!_sourceOutcomes.containsKey(sourceUrl)) {
      _sourceOutcomes[sourceUrl] = BookSourceSearchOutcomeType.needsLogin;
    }
  }

  void _markOutstandingSourcesCancelled() {
    final outstandingUrls = _sourceStatus.entries
        .where((entry) => !entry.value)
        .map((entry) => entry.key)
        .toList(growable: false);
    for (final sourceUrl in outstandingUrls) {
      _sourceStatus[sourceUrl] = true;
      if (!_sourceOutcomes.containsKey(sourceUrl)) {
        _sourceOutcomes[sourceUrl] = BookSourceSearchOutcomeType.cancelled;
        _countCancelled++;
      }
    }
  }

  /// Emit one structured terminal summary via [DiagnosticLogger].
  ///
  /// Should be called exactly once per logical search.
  void _emitSearchSummary(String keyword, {required bool cancelled}) {
    final elapsedMs = _searchStopwatch.elapsedMilliseconds;
    final digest = _keywordDigest(keyword);

    diag.DiagnosticLogger.log(
      diag.DiagnosticLogger.bookSourceEngine,
      '搜索摘要: ${cancelled ? "已取消" : "已完成"}',
      level: diag.LogLevel.info,
      details: <String, dynamic>{
        'searchId': _currentSearchId,
        'keywordDigest': digest,
        'totalSources': _countTotalSources,
        'completedSources': _completedSources,
        'succeeded': _countSucceeded,
        'empty': _countEmpty,
        'failed': _countFailed,
        'timedOut': _countTimedOut,
        'cancelled': _countCancelled,
        'webViewUnavailable': _countWebViewUnavailable,
        'ruleInvalid': _countRuleInvalid,
        'resultCount': _searchResults.length,
        'elapsedMs': elapsedMs,
      },
    );
  }

  /// Finalize the current search: emit one terminal summary and cancel
  /// the failure subscription. Only called once per logical search.
  void _finalizeSearch(String keyword, {required bool cancelled}) {
    _searchStopwatch.stop();
    _emitSearchSummary(keyword, cancelled: cancelled);
    _failureSubscription?.cancel();
    _failureSubscription = null;
  }

  /// 测试书源可用性
  Future<bool> testSource(BookSource source) async {
    try {
      if (source.searchUrl == null || source.searchUrl!.isEmpty) {
        return false;
      }

      await _bookSourceService.searchBook(source, '测试');
      return true;
    } catch (e) {
      AppLogger.instance.debug('测试书源失败: ${source.bookSourceName}, $e');
      return false;
    }
  }
}

/// 搜索统计信息
class SearchStats {
  final int totalResults;
  final int sourceCount;
  final Map<String, int> sourceStats;
  final String keyword;

  SearchStats({
    required this.totalResults,
    required this.sourceCount,
    required this.sourceStats,
    required this.keyword,
  });

  List<MapEntry<String, int>> get topSources {
    final entries = sourceStats.entries.toList();
    entries.sort((a, b) => b.value.compareTo(a.value));
    return entries.take(5).toList();
  }

  @override
  String toString() {
    return 'SearchStats(总结果: $totalResults, 书源数: $sourceCount, 关键词: $keyword)';
  }
}
