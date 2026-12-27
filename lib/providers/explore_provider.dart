import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/models/explore_result.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/ui/widgets/empty_state_widget.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/utils/cancellation_manager.dart';

/// 发现功能的状态管理类（增强版）
///
/// [PHASE 6 ENHANCED] 增强的发现Provider，包含详细日志、错误处理和用户友好的错误信息
class ExploreProvider extends ChangeNotifier {
  final BookSourceRepository _bookSourceRepository;
  final BookSourceExploreService _exploreService;
  late final BookSourceChangeNotifier _changeNotifier;

  /// 请求取消管理器
  final CancellationManager _cancellation = CancellationManager();

  ExploreProvider(this._bookSourceRepository, this._exploreService) {
    _initChangeListener();
  }

  // 所有有发现功能的书源
  List<BookSource> _exploreSources = [];
  List<BookSource> get exploreSources => _exploreSources;

  bool _isLoadingSources = false;
  bool get isLoadingSources => _isLoadingSources;

  String? _sourceListError;
  String? get sourceListError => _sourceListError;

  // 当前选中的书源
  BookSource? _currentSource;
  BookSource? get currentSource => _currentSource;

  // 当前书源的发现规则列表
  List<ExploreKind> _currentRules = [];
  List<ExploreKind> get currentRules => _currentRules;

  // 当前选中的规则
  ExploreKind? _currentRule;
  ExploreKind? get currentRule => _currentRule;

  // 当前发现结果
  ExploreResult? _currentResult;
  ExploreResult? get currentResult => _currentResult;

  // 所有书籍列表（用于UI展示）
  List<SearchBook> _books = [];
  List<SearchBook> get books => _books;

  // 状态标志
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isLoadingMore = false;
  bool get isLoadingMore => _isLoadingMore;

  bool _isRefreshing = false;
  bool get isRefreshing => _isRefreshing;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // 新增：用户友好的错误
  UserFriendlyError? _userFriendlyError;
  UserFriendlyError? get userFriendlyError => _userFriendlyError;

  // 新增：空状态类型
  EmptyStateType? _emptyStateType;
  EmptyStateType? get emptyStateType => _emptyStateType;

  // 新增：需要登录的异常
  NeedsLoginException? _needsLoginException;
  int? _verificationPage;
  int? _failedPage;
  bool get refreshFailed => _failedPage == 1 && _books.isNotEmpty;
  NeedsLoginException? get needsLoginException => _needsLoginException;

  // 当前页码
  int _currentPage = 1;
  int get currentPage => _currentPage;

  // 是否有更多数据
  bool _hasMore = true;
  bool get hasMore => _hasMore;
  bool _lastPageRepeated = false;
  bool get canAutoLoadMore => _hasMore && !_lastPageRepeated;

  // 搜索关键词（用于筛选书源）
  String _searchKeyword = '';
  String get searchKeyword => _searchKeyword;

  // 最近一次加载的分组筛选（用于“书源变更”后无感刷新当前视图）
  String? _lastGroupFilter;

  int _lastSeenRevision = -1;
  bool _reloadQueued = false;

  // 只处理列表实际构建的行。null 表示加载失败，0 表示成功但没有分类。
  final Map<String, ({int? count, DateTime? expires})> _categoryCounts = {};
  final Map<String, BookSource> _pendingCounts = {};
  final Map<String, Object> _loadingCounts = {};
  int _runningCounts = 0;
  bool _disposed = false;

  ({int? count, DateTime? expires})? exploreKindStatus(BookSource source) =>
      _categoryCounts[_exploreService.buildExploreKindsKey(source)];

  void requestExploreKindCount(BookSource source) {
    final key = _exploreService.buildExploreKindsKey(source);
    if (_disposed || _loadingCounts.containsKey(key)) return;
    final status = _categoryCounts[key];
    if (status != null) {
      final expires = status.expires;
      if (expires == null || expires.isAfter(DateTime.now())) return;
      _categoryCounts.remove(key);
      notifyListeners();
    }
    _pendingCounts[key] = source;
    _startPendingCounts();
  }

  void cancelPendingExploreKindCount(BookSource source) {
    _pendingCounts.remove(_exploreService.buildExploreKindsKey(source));
  }

  void _startPendingCounts() {
    while (_runningCounts < 2 && _pendingCounts.isNotEmpty) {
      final key = _pendingCounts.keys.first;
      final source = _pendingCounts.remove(key)!;
      final token = Object();
      _loadingCounts[key] = token;
      _runningCounts++;
      unawaited(_loadCount(key, source, token));
    }
  }

  Future<void> _loadCount(String key, BookSource source, Object token) async {
    int? count;
    try {
      final rules = await _exploreService.getExploreKindsAsync(source);
      count = rules.length;
    } catch (error, stack) {
      developer.log(
        '加载分类失败: ${source.bookSourceName}',
        name: 'ExploreProvider',
        error: error,
        stackTrace: stack,
      );
    } finally {
      _runningCounts--;
      // 刷新、退出或详情页更新后，旧结果不能覆盖新状态。
      if (_loadingCounts[key] == token) {
        _setCount(key, count);
      }
      _startPendingCounts();
    }
  }

  void _resetCounts() {
    _pendingCounts.clear();
    _loadingCounts.clear();
    _categoryCounts.clear();
  }

  void updateExploreKindCount(BookSource source, int count) {
    _setCount(_exploreService.buildExploreKindsKey(source), count);
  }

  void rememberCategoryLoadError(BookSource source, String message) {
    _setCount(_exploreService.buildExploreKindsKey(source), null);
  }

  void _setCount(String key, int? count) {
    _pendingCounts.remove(key);
    _loadingCounts.remove(key);
    _categoryCounts[key] = (
      count: count,
      expires: count == null ? null : _exploreService.exploreKindsExpiry(key),
    );
    notifyListeners();
  }

  Future<void> clearExploreKindCountCache(BookSource source) async {
    final key = _exploreService.buildExploreKindsKey(source);
    _pendingCounts.remove(key);
    _loadingCounts.remove(key);
    _categoryCounts.remove(key);
    await _exploreService.clearExploreKindsCache(source);
    if (!_disposed) notifyListeners();
  }

  /// 加载有发现功能的书源（增强版）
  Future<void> loadExploreSources({String? group}) async {
    _searchKeyword = '';
    _lastGroupFilter = group;

    developer.log(
      '[EXPLORE_PROVIDER] === Loading Explore Sources ===',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Group filter: ${group ?? "none"}',
      name: 'ExploreProvider',
    );

    try {
      _resetCounts();
      _isLoadingSources = true;
      _sourceListError = null;
      notifyListeners();

      final startTime = DateTime.now();

      if (group != null && group.isNotEmpty) {
        // 使用专门的发现书源查询方法，只返回启用且配置了 exploreUrl 的书源
        _exploreSources = await _bookSourceRepository
            .getExploreEnabledSourcesByGroup(group);
        developer.log(
          '[EXPLORE_PROVIDER] Loaded ${_exploreSources.length} explore sources for group: $group',
          name: 'ExploreProvider',
        );
      } else {
        // 使用专门的发现书源查询方法，只返回启用且配置了 exploreUrl 的书源
        _exploreSources = await _bookSourceRepository
            .getExploreEnabledSources();
        developer.log(
          '[EXPLORE_PROVIDER] Loaded ${_exploreSources.length} explore-enabled sources',
          name: 'ExploreProvider',
        );
      }

      final duration = DateTime.now().difference(startTime);
      developer.log(
        '[EXPLORE_PROVIDER] Loading completed in ${duration.inMilliseconds}ms',
        name: 'ExploreProvider',
      );

      if (_exploreSources.isEmpty) {
        developer.log(
          '[EXPLORE_PROVIDER] No explore sources found',
          name: 'ExploreProvider',
          level: 1000, // Warning
        );
      }

      _isLoadingSources = false;
      notifyListeners();
    } catch (e, stackTrace) {
      _isLoadingSources = false;
      _sourceListError = '加载书源失败，请重试。';
      developer.log(
        '[EXPLORE_PROVIDER] Error loading explore sources: $e',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      notifyListeners();
    }

    await _drainReloadQueueIfNeeded();
  }

  /// 搜索有发现功能的书源（增强版）
  Future<void> searchExploreSources(String keyword) async {
    developer.log(
      '[EXPLORE_PROVIDER] Searching sources with keyword: $keyword',
      name: 'ExploreProvider',
    );

    _searchKeyword = keyword;

    if (keyword.isEmpty) {
      await loadExploreSources(group: _lastGroupFilter);
      return;
    }

    try {
      _resetCounts();
      _isLoadingSources = true;
      _sourceListError = null;
      notifyListeners();

      final startTime = DateTime.now();

      // 发现页搜索：只搜索“已启用 + 启用发现 + 配置了 exploreUrl”的书源
      // 同时使用轻量字段投影，避免大规则 JSON 解码导致卡顿
      _exploreSources = await _bookSourceRepository.searchExploreEnabledSources(
        keyword,
      );

      final duration = DateTime.now().difference(startTime);
      developer.log(
        '[EXPLORE_PROVIDER] Search completed in ${duration.inMilliseconds}ms',
        name: 'ExploreProvider',
      );
      developer.log(
        '[EXPLORE_PROVIDER] Found ${_exploreSources.length} sources matching: $keyword',
        name: 'ExploreProvider',
      );

      if (_exploreSources.isEmpty) {
        developer.log(
          '[EXPLORE_PROVIDER] No sources matching keyword',
          name: 'ExploreProvider',
          level: 1000, // Warning
        );
      }

      _isLoadingSources = false;
      notifyListeners();
    } catch (e, stackTrace) {
      _isLoadingSources = false;
      _sourceListError = '搜索书源失败，请重试。';
      developer.log(
        '[EXPLORE_PROVIDER] Error searching sources: $e',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      notifyListeners();
    }

    await _drainReloadQueueIfNeeded();
  }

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

    // 书源列表刷新与分类请求独立，只等待书源列表自身的请求。
    if (_isLoadingSources) {
      _reloadQueued = true;
      return;
    }

    unawaited(_reloadCurrentView());
  }

  Future<void> _reloadCurrentView() async {
    if (_disposed) return;
    if (_searchKeyword.isNotEmpty) {
      await searchExploreSources(_searchKeyword);
      return;
    }
    await loadExploreSources(group: _lastGroupFilter);
  }

  Future<void> _drainReloadQueueIfNeeded() async {
    if (_disposed) return;
    if (!_reloadQueued) return;

    _reloadQueued = false;
    await _reloadCurrentView();
  }

  /// 选择书源并加载其发现规则（增强版）
  Future<void> selectSource(BookSource source) async {
    developer.log(
      '[EXPLORE_PROVIDER] === Selecting Source ===',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Source: ${source.bookSourceName}',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Source URL: ${source.bookSourceUrl}',
      name: 'ExploreProvider',
    );

    try {
      _cancellation.cancelScope(
        'explore',
        reason: 'Discovery selection changed',
      );
      _currentSource = source;
      _currentRules = _exploreService.getExploreKinds(source);
      _needsLoginException = null;
      _verificationPage = null;
      _failedPage = null;
      _currentRule = null;
      _currentResult = null;
      _books = [];
      _currentPage = 1;
      _hasMore = true;
      _errorMessage = null;

      developer.log(
        '[EXPLORE_PROVIDER] Found ${_currentRules.length} explore rules',
        name: 'ExploreProvider',
      );

      // 记录前3个规则
      for (int i = 0; i < _currentRules.length && i < 3; i++) {
        developer.log(
          '[EXPLORE_PROVIDER] Rule $i: ${_currentRules[i].title}',
          name: 'ExploreProvider',
        );
      }

      if (_currentRules.isEmpty) {
        _errorMessage = '该书源没有可用的发现规则';
        developer.log(
          '[EXPLORE_PROVIDER] No explore rules found for source',
          name: 'ExploreProvider',
          level: 1000, // Warning
        );
      }

      notifyListeners();
    } catch (e, stackTrace) {
      // 静默处理错误，只记录日志
      developer.log(
        '[EXPLORE_PROVIDER] Error selecting source (silent): $e',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      notifyListeners();
    }
  }

  /// 选择发现规则并执行发现（增强版）
  Future<void> selectRule(ExploreKind rule) async {
    developer.log(
      '[EXPLORE_PROVIDER] === Selecting Rule ===',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Rule: ${rule.title}',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] URL: ${rule.url}',
      name: 'ExploreProvider',
    );

    if (_currentSource == null) {
      _errorMessage = '请先选择书源';
      developer.log(
        '[EXPLORE_PROVIDER] No source selected',
        name: 'ExploreProvider',
        level: 1000, // Warning
      );
      notifyListeners();
      return;
    }

    try {
      _currentRule = rule;
      _currentPage = 1;
      _books = [];
      _hasMore = true;
      _errorMessage = null;

      await explore(_currentSource!, rule);
    } catch (e, stackTrace) {
      // 静默处理错误，只记录日志
      developer.log(
        '[EXPLORE_PROVIDER] Error selecting rule (silent): $e',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      notifyListeners();
    }
  }

  /// 执行发现（增强版，包含详细日志和重试）
  Future<void> explore(BookSource source, ExploreKind rule, {int? page}) async {
    final targetPage = page ?? _currentPage;

    developer.log(
      '[EXPLORE_PROVIDER] === Executing Explore ===',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Source: ${source.bookSourceName}',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Rule: ${rule.title}',
      name: 'ExploreProvider',
    );
    developer.log(
      '[EXPLORE_PROVIDER] Page: $targetPage',
      name: 'ExploreProvider',
    );

    // 创建新的取消令牌，自动取消同 key 的旧请求
    final cancelToken = _cancellation.createToken(
      'active-category',
      scope: 'explore',
    );

    try {
      _isLoading = targetPage == 1;
      _isRefreshing = _isLoading && _books.isNotEmpty;
      _isLoadingMore = targetPage > 1;
      _errorMessage = null;
      _userFriendlyError = null;
      _emptyStateType = null;
      _needsLoginException = null;
      _verificationPage = null;
      _failedPage = null;
      notifyListeners();

      final startTime = DateTime.now();

      // 调用服务，不再业务层重试
      // HTTP 失败后由底层 BookSourceFetchService 自动降级到 WebView
      final result = await _exploreService.explore(
        source,
        rule,
        page: targetPage,
        timeout: const Duration(seconds: 30),
        retryCount: 0, // 禁用业务层重试
        cancelToken: cancelToken,
      );
      if (_disposed || cancelToken.isCancelled) return;

      final duration = DateTime.now().difference(startTime);
      developer.log(
        '[EXPLORE_PROVIDER] Explore completed in ${duration.inMilliseconds}ms',
        name: 'ExploreProvider',
      );

      if (result.isSuccess) {
        developer.log(
          '[EXPLORE_PROVIDER] Explore succeeded',
          name: 'ExploreProvider',
        );
        developer.log(
          '[EXPLORE_PROVIDER] Books found: ${result.books.length}',
          name: 'ExploreProvider',
        );

        _currentResult = result;

        final previousCount = _books.length;
        if (targetPage == 1) {
          // 第一页：替换所有结果
          _books = List.of(result.books);
          developer.log(
            '[EXPLORE_PROVIDER] Replaced books with ${_books.length} items',
            name: 'ExploreProvider',
          );
        } else {
          // 后续页：去重并添加
          final existingKeys = _books.map((b) => b.fullBookKey).toSet();
          final newBooks = result.books
              .where((b) => existingKeys.add(b.fullBookKey))
              .toList();

          developer.log(
            '[EXPLORE_PROVIDER] Adding ${newBooks.length} new books (${result.books.length - newBooks.length} duplicates filtered)',
            name: 'ExploreProvider',
          );

          _books.addAll(newBooks);
        }

        _currentPage = result.currentPage;
        // A repeated page may be a sticky last page or just a temporary overlap.
        // Stop automatic requests, but keep the source's manual next page.
        _hasMore = result.hasMore;
        _lastPageRepeated = targetPage > 1 && _books.length == previousCount;

        developer.log(
          '[EXPLORE_PROVIDER] Total books: ${_books.length}',
          name: 'ExploreProvider',
        );
        developer.log(
          '[EXPLORE_PROVIDER] Has more: $_hasMore',
          name: 'ExploreProvider',
        );

        // 空结果不再报错，只记录日志
        if (_books.isEmpty && !_isLoading) {
          developer.log(
            '[EXPLORE_PROVIDER] No books found in result (silent)',
            name: 'ExploreProvider',
            level: 1000, // Warning
          );
        }
      } else {
        // 失败时记录日志
        developer.log(
          '[EXPLORE_PROVIDER] Explore failed: ${result.error}',
          name: 'ExploreProvider',
          level: 1000, // Warning
        );
        developer.log(
          '[EXPLORE_PROVIDER] Error type: ${result.errorType}',
          name: 'ExploreProvider',
          level: 1000, // Warning
        );

        // 根据错误类型决定是否设置友好错误提示
        // 网络错误（含超时）和防爬错误（含403）需要提示用户
        if (result.errorType == ExploreErrorType.networkError) {
          _userFriendlyError = UserFriendlyError.fromException(
            result.error ?? 'Network error',
          );
          _emptyStateType = EmptyStateType.error;
        } else if (result.errorType == ExploreErrorType.antiBotBlocked) {
          // 403/反爬错误，提示用户可能需要验证
          _userFriendlyError = UserFriendlyError(
            type: ErrorType.permission,
            title: '访问被拒绝',
            message: '书源服务器拒绝了请求\n可能触发了反爬机制或需要验证',
            suggestion: '尝试在浏览器中打开书源网址完成验证后重试',
            actions: const [ErrorAction.retry, ErrorAction.switchSource],
            icon: Icons.block,
            originalError: result.error,
          );
          _emptyStateType = EmptyStateType.error;
        }
        _recordFailure(
          targetPage,
          ruleMismatch: result.errorType == ExploreErrorType.ruleMismatch,
        );
      }
    } on NeedsLoginException catch (e) {
      if (_disposed || cancelToken.isCancelled) return;
      _needsLoginException = e;
      _verificationPage = targetPage;
      _errorMessage = e.message;
      _emptyStateType = EmptyStateType.error;
    } catch (e, stackTrace) {
      if (_disposed ||
          cancelToken.isCancelled ||
          (e is DioException && e.type == DioExceptionType.cancel)) {
        return;
      }
      developer.log(
        'Explore failed',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      _userFriendlyError = UserFriendlyError.fromException(e);
      _recordFailure(targetPage);
    } finally {
      if (!_disposed && !cancelToken.isCancelled) {
        _isLoading = false;
        _isLoadingMore = false;
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  void _recordFailure(int page, {bool ruleMismatch = false}) {
    // Do not advance or clear the last successful page on a failed refresh.
    _failedPage = page;
    _emptyStateType = EmptyStateType.error;
    _errorMessage = _books.isEmpty
        ? (ruleMismatch ? '无法解析书单，请检查书源规则。' : '未能加载书单，请稍后重试。')
        : page == 1
        ? '刷新失败，已保留当前书单'
        : '下一页加载失败';
  }

  Future<void> retryFailedPage() async {
    final page = _failedPage;
    if (page == null || _currentRule == null || _currentSource == null) return;
    await explore(_currentSource!, _currentRule!, page: page);
  }

  /// Resume the request that produced this verification prompt.
  Future<void> retryAfterVerification(NeedsLoginException verification) async {
    final page = _verificationPage;
    final source = _currentSource;
    final rule = _currentRule;
    if (!identical(_needsLoginException, verification) ||
        page == null ||
        source == null ||
        rule == null) {
      return;
    }
    await explore(source, rule, page: page);
  }

  /// 加载更多（下一页）
  Future<void> loadMore() async {
    if (_failedPage != null || _needsLoginException != null || _isLoading) {
      return;
    }
    developer.log(
      '[EXPLORE_PROVIDER] Loading more (next page)',
      name: 'ExploreProvider',
    );

    if (!_hasMore) {
      developer.log(
        '[EXPLORE_PROVIDER] No more pages',
        name: 'ExploreProvider',
      );
      return;
    }

    if (_isLoadingMore) {
      developer.log(
        '[EXPLORE_PROVIDER] Already loading more',
        name: 'ExploreProvider',
      );
      return;
    }

    if (_currentSource == null || _currentRule == null) {
      developer.log(
        '[EXPLORE_PROVIDER] Source or rule not selected',
        name: 'ExploreProvider',
        level: 1000, // Warning
      );
      return;
    }

    await explore(_currentSource!, _currentRule!, page: _currentPage + 1);
  }

  /// 刷新当前发现结果
  Future<void> refresh() async {
    if (_isLoading ||
        _isLoadingMore ||
        _currentSource == null ||
        _currentRule == null) {
      return;
    }
    await explore(_currentSource!, _currentRule!, page: 1);
  }

  /// 清除当前选择
  void clearSelection() {
    cancelAllRequests(silent: true);
    developer.log(
      '[EXPLORE_PROVIDER] Clearing selection',
      name: 'ExploreProvider',
    );

    _currentSource = null;
    _currentRule = null;
    _currentRules = [];
    _currentResult = null;
    _books = [];
    _currentPage = 1;
    _hasMore = true;
    _needsLoginException = null;
    _verificationPage = null;
    _failedPage = null;
    _errorMessage = null;
    notifyListeners();
  }

  /// 清除错误信息
  void clearError() {
    developer.log('[EXPLORE_PROVIDER] Clearing error', name: 'ExploreProvider');

    _errorMessage = null;
    _failedPage = null;
    _userFriendlyError = null;
    _emptyStateType = null;
    _needsLoginException = null;
    notifyListeners();
  }

  /// 获取发现分组列表
  Future<List<String>> getExploreGroups() async {
    developer.log(
      '[EXPLORE_PROVIDER] Getting explore groups',
      name: 'ExploreProvider',
    );

    try {
      final groups = await _bookSourceRepository.getExploreGroups();
      developer.log(
        '[EXPLORE_PROVIDER] Found ${groups.length} groups',
        name: 'ExploreProvider',
      );
      return groups;
    } catch (e, stackTrace) {
      developer.log(
        '[EXPLORE_PROVIDER] Error getting explore groups: $e',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  /// 获取有发现功能的书源数量
  Future<int> getExploreSourceCount() async {
    developer.log(
      '[EXPLORE_PROVIDER] Getting explore source count',
      name: 'ExploreProvider',
    );

    try {
      final count = await _bookSourceRepository.getExploreEnabledSourceCount();
      developer.log(
        '[EXPLORE_PROVIDER] Explore source count: $count',
        name: 'ExploreProvider',
      );
      return count;
    } catch (e, stackTrace) {
      developer.log(
        '[EXPLORE_PROVIDER] Error getting explore source count: $e',
        name: 'ExploreProvider',
        error: e,
        stackTrace: stackTrace,
      );
      return 0;
    }
  }

  /// 检查书源是否支持发现
  bool isExploreEnabled(BookSource source) {
    return _exploreService.isExploreEnabled(source);
  }

  /// 获取书源的发现规则数量
  int getExploreKindCount(BookSource source) {
    return _exploreService.getExploreKindCount(source);
  }

  /// 取消所有进行中的请求
  ///
  /// 可在页面退出时主动调用，避免等待 dispose
  /// [silent] 为 true 时不调用 notifyListeners()，适用于 dispose 场景
  void cancelAllRequests({bool silent = false}) {
    developer.log(
      '[EXPLORE_PROVIDER] Cancelling all requests (${_cancellation.activeCount} active, silent: $silent)',
      name: 'ExploreProvider',
    );
    _cancellation.cancelAll(reason: 'User cancelled');
    _isLoading = false;
    _isLoadingMore = false;
    _isRefreshing = false;
    if (!silent) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    developer.log('[EXPLORE_PROVIDER] Disposing', name: 'ExploreProvider');

    // 取消所有进行中的请求
    _cancellation.cancelAll(reason: 'Provider disposed');

    // 已发出的请求可能稍后完成，不再回写状态。
    _disposed = true;
    if (_lastSeenRevision != -1) {
      _changeNotifier.removeListener(_onBookSourceChanged);
    }
    _resetCounts();

    _exploreSources = [];
    _currentSource = null;
    _currentRules = [];
    _currentRule = null;
    _currentResult = null;
    _books = [];
    super.dispose();
  }
}
