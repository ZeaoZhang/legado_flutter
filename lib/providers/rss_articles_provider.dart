import 'package:flutter/cupertino.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cancellation_manager.dart';
import 'dart:async';
import 'package:legado_ios/models/rss_article_list_scope.dart';

import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/services/rss/rss_sort_url_resolver.dart';
import 'package:legado_ios/services/rss/rss_pagination_service.dart';

/// 排序/分类条目
class SortEntry {
  final String name;
  final String url;

  const SortEntry({required this.name, required this.url});
}

/// 文章排序方式
enum ArticleSortType {
  timeDesc('时间倒序'), // 最新在前（默认）
  timeAsc('时间正序'), // 最早在前
  titleAsc('标题 A-Z'), // 标题字母序
  unreadFirst('未读优先'); // 未读文章在前

  const ArticleSortType(this.label);
  final String label;
}

enum RssArticleDensity {
  balanced('平衡', 0, CupertinoIcons.text_alignleft),
  compact('紧凑', 3, CupertinoIcons.list_bullet);

  const RssArticleDensity(this.label, this.legacyStyle, this.icon);

  final String label;
  final int legacyStyle;
  final IconData icon;

  static RssArticleDensity fromLegacyStyle(int style) {
    return style == 3 ? RssArticleDensity.compact : RssArticleDensity.balanced;
  }
}

/// Provider: 管理 RSS 文章列表、刷新状态与错误提示
class RssArticlesProvider extends ChangeNotifier {
  RssArticlesProvider({
    RssRepository? repository,
    RssRefreshManager? refreshManager,
    Future<RssRefreshTask> Function(String sourceUrl, {bool force})?
    refreshInvoker,
  }) : _repository =
           repository ?? RssRepository(databaseService: DatabaseService()) {
    _refreshManager = refreshManager;
    _enqueueRefresh = refreshInvoker ?? _enqueueWithRefreshManager;
  }

  Future<RssRefreshTask> _enqueueWithRefreshManager(
    String sourceUrl, {
    bool force = false,
  }) {
    final manager = _refreshManager ??= RssRefreshManager();
    return manager.enqueue(sourceUrl, force: force);
  }

  final RssRepository _repository;
  RssRefreshManager? _refreshManager;
  RssPaginationService? _paginationService;
  bool _isDisposed = false;
  RssPaginationService get _paginationServiceInstance =>
      _paginationService ??= RssPaginationService();

  /// 请求取消管理器
  final CancellationManager _cancellation = CancellationManager();

  /// 当前刷新任务
  RssRefreshTask? _currentRefreshTask;
  Object? _refreshAttempt;
  late final Future<RssRefreshTask> Function(String sourceUrl, {bool force})
  _enqueueRefresh;
  final int _pageSize = 50;

  List<RssArticle> _articles = <RssArticle>[];
  bool _isLoading = false;
  bool _isRefreshing = false;
  String? _error;
  RssSource? _source;
  RssRefreshResult? _lastResult;

  RssArticleListScope _scope = const RssArticleListScope.all();
  Map<String, RssSource> _sourceByUrl = <String, RssSource>{};
  String? _inlineError;

  // ===== 选择模式相关状态 =====
  bool _isSelectionMode = false;
  Set<String> _selectedArticleKeys = {};

  // ===== 本地分页相关状态（从数据库加载） =====
  int _currentPage = 0;
  bool _hasMoreData = true;
  bool _isLoadingMore = false;
  Future<void>? _localReadTail;
  int _localReadGeneration = 0;

  // ===== 网络分页相关状态（从网络按页加载） =====
  int _networkPage = 1;
  bool _isLoadingNetworkPage = false;
  bool _hasNextNetworkPage = true;
  List<RssArticle> _networkPageArticles = [];
  bool _isNetworkPaginationMode = false;
  String? _paginationUrlTemplate;

  // 文章列表密度（由 RSS 源配置控制，兼容旧 articleStyle 整数）
  RssArticleDensity _articleDensity = RssArticleDensity.balanced;

  List<SortEntry> _sortEntries = [];
  String? _currentSort;
  ArticleSortType _sortType = ArticleSortType.timeDesc;

  List<RssArticle> get articles => List.unmodifiable(_articles);

  /// 根据当前选中的分类筛选并排序文章
  List<RssArticle> get sortedAndFilteredArticles {
    // 先筛选分类
    List<RssArticle> filtered;
    if (_currentSort == null || _sortEntries.length <= 1) {
      filtered = articles;
    } else {
      filtered = _articles.where((a) => a.sort == _currentSort).toList();
    }

    // 再排序（在内存中进行，不影响数据库）
    // 使用 pubDateTime（DateTime）而非 pubDate（String）进行正确的时间比较
    // Star time (not publication date) defines the repository's page order.
    // Sorting equal publication dates again can shuffle rows across reloads.
    if (_scope.kind == RssArticleListScopeKind.starred &&
        _sortType == ArticleSortType.timeDesc) {
      return filtered;
    }
    final sorted = List<RssArticle>.from(filtered);
    switch (_sortType) {
      case ArticleSortType.timeDesc:
        sorted.sort((a, b) {
          final aTime = a.pubDateTime;
          final bTime = b.pubDateTime;
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return bTime.compareTo(aTime);
        });
        break;
      case ArticleSortType.timeAsc:
        sorted.sort((a, b) {
          final aTime = a.pubDateTime;
          final bTime = b.pubDateTime;
          if (aTime == null && bTime == null) return 0;
          if (aTime == null) return 1;
          if (bTime == null) return -1;
          return aTime.compareTo(bTime);
        });
        break;
      case ArticleSortType.titleAsc:
        sorted.sort((a, b) => a.title.compareTo(b.title));
        break;
      case ArticleSortType.unreadFirst:
        sorted.sort((a, b) {
          if (a.read == b.read) {
            // 同样的已读状态，按时间倒序
            final aTime = a.pubDateTime;
            final bTime = b.pubDateTime;
            if (aTime == null && bTime == null) return 0;
            if (aTime == null) return 1;
            if (bTime == null) return -1;
            return bTime.compareTo(aTime);
          }
          return a.read ? 1 : -1; // 未读在前
        });
        break;
    }

    return sorted;
  }

  /// 兼容旧接口：历史代码仍使用 filteredArticles
  List<RssArticle> get filteredArticles => sortedAndFilteredArticles;

  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing;
  String? get error => _error;
  RssSource? get source => _source;
  RssRefreshResult? get lastResult => _lastResult;
  bool get hasArticles => _articles.isNotEmpty;
  int get articleStyle => _articleDensity.legacyStyle;
  RssArticleDensity get articleDensity => _articleDensity;
  List<SortEntry> get sortEntries => List.unmodifiable(_sortEntries);
  RssArticleListScope get scope => _scope;
  Map<String, RssSource> get sourceByUrl => Map.unmodifiable(_sourceByUrl);
  String? get inlineError => _inlineError;
  String? get currentSort => _currentSort;
  ArticleSortType get sortType => _sortType;

  bool get isSelectionMode => _isSelectionMode;
  Set<String> get selectedArticleKeys => Set.unmodifiable(_selectedArticleKeys);
  int get selectedCount => _selectedArticleKeys.length;

  bool isSelected(RssArticle article) =>
      _selectedArticleKeys.contains(article.key);

  /// 是否还有更多数据
  bool get hasMoreData => _hasMoreData;

  /// 是否正在加载更多
  bool get isLoadingMore => _isLoadingMore;

  /// 当前页码（从 0 开始）
  int get currentPage => _currentPage;

  // ===== 网络分页 getter =====

  /// 当前网络页码（从 1 开始）
  int get networkPage => _networkPage;

  /// 是否正在加载网络页面
  bool get isLoadingNetworkPage => _isLoadingNetworkPage;

  /// 是否有下一网络页
  bool get hasNextNetworkPage => _hasNextNetworkPage;

  /// 当前网络页的文章列表
  List<RssArticle> get networkPageArticles =>
      List.unmodifiable(_networkPageArticles);

  /// 是否处于网络分页模式
  bool get isNetworkPaginationMode => _isNetworkPaginationMode;

  /// 是否支持网络分页（有分页模板）
  bool get supportsNetworkPagination => _paginationUrlTemplate != null;

  /// 设置文章列表样式
  ///
  /// 会同步更新内存中的源配置，并在源存在时持久化到数据库。
  Future<void> setArticleStyle(int style) {
    return setArticleDensity(RssArticleDensity.fromLegacyStyle(style));
  }

  /// 设置文章列表密度。
  ///
  /// 会同步更新内存中的源配置，并在源存在时持久化到数据库。
  Future<void> setArticleDensity(RssArticleDensity density) async {
    if (_articleDensity == density) return;

    _articleDensity = density;
    try {
      if (_source != null) {
        final RssSource updatedSource = _source!.copyWith(
          articleStyle: density.legacyStyle,
        );
        await _repository.updateSource(updatedSource);
        _source = updatedSource;
      }
    } catch (e, stackTrace) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] setArticleDensity failed: $e',
      );
      AppLogger.instance.debug(stackTrace.toString());
    } finally {
      notifyListeners();
    }
  }

  /// 设置排序方式
  void setSortType(ArticleSortType sortType) {
    if (_sortType == sortType) return;
    _sortType = sortType;
    notifyListeners();
  }

  Future<void> initialize(RssSource source) {
    return initializeScope(RssArticleListScope.source(source));
  }

  /// 初始化指定文章列表 scope 并加载数据库中的缓存文章。
  Future<void> initializeScope(RssArticleListScope scope) async {
    if (_isLoading) return;
    AppLogger.instance.debug(
      '[RssArticlesProvider] initializeScope: loading scope=${scope.code}',
    );
    if (_scope != scope) _articles = <RssArticle>[];
    _localReadGeneration++;
    _scope = scope;
    _source = scope.source;
    _lastResult = null;
    _isLoading = true;
    _currentPage = 0;
    _hasMoreData = true;
    _isLoadingMore = false;
    _error = null;
    _inlineError = null;
    _networkPage = 1;
    _isLoadingNetworkPage = false;
    _hasNextNetworkPage = true;
    _networkPageArticles = <RssArticle>[];
    _isNetworkPaginationMode = false;
    _paginationUrlTemplate = null;
    notifyListeners();

    try {
      await _loadSourceMap();
      if (scope.isSource) {
        final RssSource? dbSource = await _repository.getSourceByUrl(
          scope.source!.sourceUrl,
        );
        _source = dbSource ?? scope.source;
        _scope = RssArticleListScope.source(_source!);
        _articleDensity = RssArticleDensity.fromLegacyStyle(
          _source?.articleStyle ?? 0,
        );
        await _parseSortEntriesAsync();
        await _detectPaginationTemplate();
      } else {
        _source = null;
        _sortEntries = <SortEntry>[];
        _currentSort = null;
        _articleDensity = RssArticleDensity.balanced;
      }
      await _loadArticles();
    } catch (e, stackTrace) {
      _error = '加载失败，请重试';
      AppLogger.instance.debug(
        '[RssArticlesProvider] initializeScope failed: $e',
      );
      AppLogger.instance.debug(stackTrace.toString());
    } finally {
      _isLoading = false;
      if (!_isDisposed) notifyListeners();
    }
  }

  Future<void> _loadSourceMap() async {
    final sources = await _repository.getAllSources();
    _sourceByUrl = {for (final source in sources) source.sourceUrl: source};
  }

  /// 检测分页模板
  ///
  /// 通过 RssSortUrlResolver 检测是否支持 WordPress/Typecho 风格分页
  /// 根据当前分类 (_currentSort) 选择正确的模板
  Future<void> _detectPaginationTemplate() async {
    if (_source == null ||
        _source!.singleUrl ||
        _source!.sortUrl?.trim().isNotEmpty != true) {
      _paginationUrlTemplate = null;
      return;
    }
    try {
      final entries = await RssSortUrlResolver.instance.resolve(_source!);
      if (entries.isEmpty) {
        _paginationUrlTemplate = null;
        return;
      }

      // 根据当前分类选择对应的模板
      final targetEntry = _currentSort == null
          ? entries.first
          : entries.firstWhere(
              (e) => e.name == _currentSort,
              orElse: () => entries.first,
            );

      _paginationUrlTemplate = targetEntry.isPaginated
          ? targetEntry.urlTemplate
          : null;
      AppLogger.instance.debug(
        '[RssArticlesProvider] Detected pagination template (sort=$_currentSort): $_paginationUrlTemplate',
      );
    } catch (e) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] _detectPaginationTemplate failed: $e',
      );
    }
  }

  /// 重新从数据库读取文章
  Future<void> reload() async {
    if (_scope.isSource && _source == null) return;
    final generation = _localReadGeneration;
    try {
      await _loadArticles(keepLoadedPages: true);
      if (_isDisposed || generation != _localReadGeneration) return;
      _error = null;
      notifyListeners();
    } catch (e, stackTrace) {
      if (_isDisposed || generation != _localReadGeneration) return;
      _error = '加载失败，请重试';
      AppLogger.instance.debug(
        '[RssArticlesProvider] reload failed (silent): $e',
      );
      AppLogger.instance.debug(stackTrace.toString());
      notifyListeners();
    }
  }

  /// 加载更多文章
  Future<void> loadMoreArticles() async {
    if (_isLoading ||
        _isRefreshing ||
        _isLoadingMore ||
        !_hasMoreData ||
        (_scope.isSource && _source == null)) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] loadMoreArticles: skipped (isLoadingMore=$_isLoadingMore, hasMore=$_hasMoreData, scope=${_scope.code}, source=${_source?.sourceUrl})',
      );
      return;
    }

    AppLogger.instance.debug(
      '[RssArticlesProvider] loadMoreArticles: starting',
    );
    final generation = _localReadGeneration;
    _isLoadingMore = true;
    notifyListeners();

    try {
      await _loadArticles(isLoadMore: true);
    } catch (e, stackTrace) {
      // 静默处理加载更多错误，只记录日志
      AppLogger.instance.debug(
        '[RssArticlesProvider] loadMoreArticles failed (silent): $e',
      );
      AppLogger.instance.debug(stackTrace.toString());
    } finally {
      if (!_isDisposed && generation == _localReadGeneration) {
        _isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  /// 解析 sortUrl 生成分类列表（异步版本）
  ///
  /// 使用 RssSortUrlResolver 统一处理，支持：
  /// - 静态分类列表（name::url 格式）
  /// - JS 动态生成（`<js>...</js>` 或 `@js:...`）
  /// - 跳过无 :: 的纯文本行（如分组标题 "看👀"）
  Future<void> _parseSortEntriesAsync() async {
    if (_source == null ||
        _source!.singleUrl ||
        _source!.sortUrl?.trim().isNotEmpty != true) {
      _sortEntries = [];
      _currentSort = null;
      return;
    }

    try {
      final resolvedEntries = await RssSortUrlResolver.instance.resolve(
        _source!,
      );
      _sortEntries = resolvedEntries
          .map((e) => SortEntry(name: e.name, url: e.url))
          .toList();
      _currentSort = _sortEntries.isNotEmpty ? _sortEntries.first.name : null;
    } catch (e) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] _parseSortEntriesAsync failed: $e',
      );
      _sortEntries = [];
      _currentSort = null;
    }
  }

  /// 选择分类
  ///
  /// 切换分类时重新检测分页模板，并处理网络分页模式
  Future<void> selectSort(String sortName) async {
    if (_currentSort == sortName) return;
    _currentSort = sortName;

    // 重新检测分页模板（不同分类可能有不同的分页配置）
    await _detectPaginationTemplate();

    // 如果当前分类不支持分页但处于网络分页模式，退出该模式
    if (_paginationUrlTemplate == null && _isNetworkPaginationMode) {
      exitNetworkPaginationMode();
      return;
    }

    // 如果处于网络分页模式，重新加载第1页
    if (_isNetworkPaginationMode) {
      _networkPageArticles = [];
      _networkPage = 1;
      notifyListeners();
      await loadNetworkPage(1);
      return;
    }

    notifyListeners();
  }

  /// 触发网络刷新
  Future<void> refresh({bool force = false}) async {
    if (!_scope.supportsNetworkRefresh ||
        _source == null ||
        _isLoading ||
        _isRefreshing ||
        _isLoadingMore) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] refresh: skipped (scope=${_scope.code}, source=${_source?.sourceUrl}, isRefreshing=$_isRefreshing)',
      );
      return;
    }

    AppLogger.instance.debug(
      '[RssArticlesProvider] refresh: starting for ${_source!.sourceUrl} (force=$force)',
    );
    final scope = _scope;
    final attempt = _refreshAttempt = Object();
    _isRefreshing = true;
    _lastResult = null;
    _error = null;
    _inlineError = null;
    notifyListeners();

    try {
      final RssRefreshTask task = await _enqueueRefresh(
        _source!.sourceUrl,
        force: force,
      );
      if (_refreshAttempt == attempt) {
        _currentRefreshTask = task;
      } else {
        task.cancel();
      }
      final RssRefreshResult result = await task.future;
      if (_refreshAttempt != attempt || _scope != scope) return;
      await _loadArticles(keepLoadedPages: true);
      if (_refreshAttempt != attempt || _scope != scope || task.isCancelled) {
        return;
      }
      _lastResult = result;
      if (result.hasPartialFailure) {
        _inlineError = '刷新部分失败，已保留获取的文章';
      }
      AppLogger.instance.debug(
        '[RssArticlesProvider] refresh: finished successfully',
      );
    } catch (e, stackTrace) {
      if (_refreshAttempt != attempt ||
          _scope != scope ||
          _currentRefreshTask?.isCancelled == true) {
        return;
      }
      _inlineError = _articles.isEmpty
          ? '刷新失败，请重试'
          : '刷新失败，已保留当前文章';
      AppLogger.instance.debug('[RssArticlesProvider] refresh failed: $e');
      AppLogger.instance.debug(stackTrace.toString());
    } finally {
      if (_refreshAttempt == attempt) {
        _refreshAttempt = null;
        _currentRefreshTask = null;
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  /// 标记文章为已读
  Future<void> markArticleRead(RssArticle article) async {
    if (article.read) {
      return;
    }
    try {
      await _repository.markArticleAsRead(
        origin: article.origin,
        link: article.link,
      );
      final int index = _articles.indexWhere((item) => item.key == article.key);
      if (index != -1) {
        _articles[index] = _articles[index].markAsRead();
        notifyListeners();
      }
    } catch (e) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] markArticleRead failed: $e',
      );
    }
  }

  /// 标记文章为未读
  Future<void> markArticleUnread(RssArticle article) async {
    if (!article.read) {
      return;
    }
    try {
      await _repository.markArticleAsUnread(
        origin: article.origin,
        link: article.link,
      );
      final int index = _articles.indexWhere((item) => item.key == article.key);
      if (index != -1) {
        _articles[index] = _articles[index].markAsUnread();
        notifyListeners();
      }
    } catch (e) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] markArticleUnread failed: $e',
      );
    }
  }

  /// 进入选择模式
  void enterSelectionMode() {
    AppLogger.instance.debug('[RssArticlesProvider] enterSelectionMode');
    _isSelectionMode = true;
    _selectedArticleKeys.clear();
    notifyListeners();
  }

  /// 退出选择模式
  void exitSelectionMode() {
    AppLogger.instance.debug(
      '[RssArticlesProvider] exitSelectionMode (selected=${_selectedArticleKeys.length})',
    );
    _isSelectionMode = false;
    _selectedArticleKeys.clear();
    notifyListeners();
  }

  /// 切换文章选择状态
  void toggleArticleSelection(RssArticle article) {
    final key = article.key;
    if (_selectedArticleKeys.contains(key)) {
      _selectedArticleKeys.remove(key);
    } else {
      _selectedArticleKeys.add(key);
    }
    AppLogger.instance.debug(
      '[RssArticlesProvider] toggleArticleSelection: key=$key, selected=${_selectedArticleKeys.length}',
    );
    notifyListeners();
  }

  /// 全选
  void selectAll() {
    _selectedArticleKeys.clear();
    _selectedArticleKeys.addAll(_articles.map((a) => a.key));
    AppLogger.instance.debug(
      '[RssArticlesProvider] selectAll: selected=${_selectedArticleKeys.length}, total=${_articles.length}',
    );
    notifyListeners();
  }

  /// 反选
  void invertSelection() {
    final allKeys = _articles.map((a) => a.key).toSet();
    final newSelection = allKeys.difference(_selectedArticleKeys);
    _selectedArticleKeys = newSelection;
    AppLogger.instance.debug(
      '[RssArticlesProvider] invertSelection: selected=${_selectedArticleKeys.length}, total=${_articles.length}',
    );
    notifyListeners();
  }

  /// 批量标记已读
  Future<void> batchMarkAsRead() async {
    if (_selectedArticleKeys.isEmpty) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] batchMarkAsRead: skipped (empty selection)',
      );
      return;
    }

    final sourceUrl = _source?.sourceUrl;
    final selectedArticles = _articles
        .where((article) => _selectedArticleKeys.contains(article.key))
        .toList(growable: false);
    AppLogger.instance.info(
      '[RssArticlesProvider] batchMarkAsRead: starting (count=${selectedArticles.length}, source=$sourceUrl)',
    );

    try {
      await _repository.markArticlesAsReadByArticle(selectedArticles);
      await reload();
      exitSelectionMode();
      AppLogger.instance.info(
        '[RssArticlesProvider] batchMarkAsRead: success (count=${selectedArticles.length}, source=$sourceUrl)',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssArticlesProvider] 批量标记已读失败 (count=${selectedArticles.length}, source=$sourceUrl)',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  /// 批量标记未读
  Future<void> batchMarkAsUnread() async {
    if (_selectedArticleKeys.isEmpty) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] batchMarkAsUnread: skipped (empty selection)',
      );
      return;
    }

    final sourceUrl = _source?.sourceUrl;
    final selectedArticles = _articles
        .where((article) => _selectedArticleKeys.contains(article.key))
        .toList(growable: false);
    AppLogger.instance.info(
      '[RssArticlesProvider] batchMarkAsUnread: starting (count=${selectedArticles.length}, source=$sourceUrl)',
    );

    try {
      await _repository.markArticlesAsUnreadByArticle(selectedArticles);
      await reload();
      exitSelectionMode();
      AppLogger.instance.info(
        '[RssArticlesProvider] batchMarkAsUnread: success (count=${selectedArticles.length}, source=$sourceUrl)',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssArticlesProvider] 批量标记未读失败 (count=${selectedArticles.length}, source=$sourceUrl)',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  /// 批量删除
  Future<void> batchDelete() async {
    if (_selectedArticleKeys.isEmpty) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] batchDelete: skipped (empty selection)',
      );
      return;
    }

    final sourceUrl = _source?.sourceUrl;
    final selectedArticles = _articles
        .where((article) => _selectedArticleKeys.contains(article.key))
        .toList(growable: false);
    AppLogger.instance.info(
      '[RssArticlesProvider] batchDelete: starting (count=${selectedArticles.length}, source=$sourceUrl)',
    );

    try {
      await _repository.deleteArticlesByArticle(selectedArticles);
      await reload();
      exitSelectionMode();
      AppLogger.instance.info(
        '[RssArticlesProvider] batchDelete: success (count=${selectedArticles.length}, source=$sourceUrl)',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssArticlesProvider] 批量删除失败 (count=${selectedArticles.length}, source=$sourceUrl)',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  /// 清空所有文章
  Future<void> deleteAllArticles() async {
    if (_source == null) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] deleteAllArticles: skipped (source is null)',
      );
      return;
    }

    final sourceUrl = _source!.sourceUrl;
    AppLogger.instance.info(
      '[RssArticlesProvider] deleteAllArticles: starting (source=$sourceUrl)',
    );

    try {
      await _repository.deleteAllArticles(sourceUrl);
      await reload();
      if (_isSelectionMode) {
        exitSelectionMode();
      }
      AppLogger.instance.info(
        '[RssArticlesProvider] deleteAllArticles: success (source=$sourceUrl)',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssArticlesProvider] 清空文章失败 (source=$sourceUrl)',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  /// 清空所有阅读记录
  Future<void> deleteAllReadRecords() async {
    AppLogger.instance.info(
      '[RssArticlesProvider] deleteAllReadRecords: starting',
    );

    try {
      await _repository.deleteAllReadRecords();
      await reload();
      if (_isSelectionMode) {
        exitSelectionMode();
      }
      AppLogger.instance.info(
        '[RssArticlesProvider] deleteAllReadRecords: success',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssArticlesProvider] 清空阅读记录失败', e, stackTrace);
      rethrow;
    }
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  /// 取消所有进行中的请求
  void cancelAllRequests() {
    _refreshAttempt = null;
    _currentRefreshTask?.cancel();
    _currentRefreshTask = null;
    _cancellation.cancelAll(reason: 'User cancelled');
    _isRefreshing = false;
    _isLoading = false;
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    // 取消所有进行中的请求
    cancelAllRequests();
    super.dispose();
  }

  Future<void> _loadArticles({
    bool isLoadMore = false,
    bool keepLoadedPages = false,
  }) async {
    final scope = _scope;
    final generation = _localReadGeneration;
    // Resolve the offset and reload depth after the preceding read commits.
    final previousRead = _localReadTail;
    final done = Completer<void>();
    _localReadTail = done.future;
    try {
      if (previousRead != null) await previousRead;
      if (_isDisposed ||
          generation != _localReadGeneration ||
          scope != _scope) {
        return;
      }
      if (isLoadMore && !_hasMoreData) return;
      await _readArticles(scope, generation, isLoadMore, keepLoadedPages);
    } finally {
      if (identical(_localReadTail, done.future)) _localReadTail = null;
      done.complete();
    }
  }

  Future<void> _readArticles(
    RssArticleListScope scope,
    int generation,
    bool isLoadMore,
    bool keepLoadedPages,
  ) async {
    final limit = keepLoadedPages && _articles.length > _pageSize
        ? _articles.length
        : _pageSize;

    try {
      AppLogger.instance.debug(
        '[RssArticlesProvider] _loadArticles: querying scope=${_scope.code} (page=$_currentPage, loadMore=$isLoadMore)',
      );

      final int offset = isLoadMore ? _articles.length : 0;
      late final List<RssArticle> items;
      switch (scope.kind) {
        case RssArticleListScopeKind.source:
          items = await _repository.getLatestArticlesWithRead(
            scope.source!.sourceUrl,
            limit: limit,
            offset: offset,
          );
          break;
        case RssArticleListScopeKind.all:
          items = await _repository.getAllLatestArticlesWithRead(
            limit: limit,
            offset: offset,
          );
          break;
        case RssArticleListScopeKind.unread:
          items = await _repository.getAllUnreadArticlesWithRead(
            limit: limit,
            offset: offset,
          );
          break;
        case RssArticleListScopeKind.starred:
          items = await _repository.getAllStarredArticlesWithRead(
            limit: limit,
            offset: offset,
          );
          break;
      }

      if (_isDisposed ||
          generation != _localReadGeneration ||
          scope != _scope) {
        return;
      }
      if (isLoadMore) {
        _articles.addAll(items);
      } else {
        _articles = items;
      }
      _currentPage = _articles.isEmpty
          ? 0
          : (_articles.length - 1) ~/ _pageSize;

      _hasMoreData = items.length >= limit;

      AppLogger.instance.debug(
        '[RssArticlesProvider] _loadArticles: loaded ${items.length} articles, total=${_articles.length}, hasMore=$_hasMoreData, offset=$offset',
      );
    } catch (e, stackTrace) {
      // 静默处理加载文章错误，只记录日志
      AppLogger.instance.debug(
        '[RssArticlesProvider] _loadArticles failed (silent): $e',
      );
      AppLogger.instance.debug(stackTrace.toString());
      rethrow;
    }
  }

  // ===== 网络分页方法 =====

  /// 进入网络分页模式
  ///
  /// 切换到按页浏览模式，从网络获取指定页的文章
  Future<void> enterNetworkPaginationMode() async {
    if (!_scope.supportsNetworkPagination || !supportsNetworkPagination) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] enterNetworkPaginationMode: pagination not supported',
      );
      return;
    }

    _isNetworkPaginationMode = true;
    _networkPage = 1;
    notifyListeners();

    // 加载第一页
    await loadNetworkPage(1);
  }

  /// 退出网络分页模式
  ///
  /// 返回本地缓存模式，显示数据库中的文章
  void exitNetworkPaginationMode() {
    _isNetworkPaginationMode = false;
    _networkPage = 1;
    _networkPageArticles = [];
    notifyListeners();
  }

  /// 加载指定网络页
  ///
  /// [page] 要加载的页码（从 1 开始）
  Future<void> loadNetworkPage(int page) async {
    if (_source == null || _paginationUrlTemplate == null) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] loadNetworkPage: source or template is null',
      );
      return;
    }

    if (_isLoadingNetworkPage) {
      AppLogger.instance.debug(
        '[RssArticlesProvider] loadNetworkPage: already loading',
      );
      return;
    }

    AppLogger.instance.debug(
      '[RssArticlesProvider] loadNetworkPage: loading page $page',
    );

    _isLoadingNetworkPage = true;
    _error = null;
    notifyListeners();

    try {
      final articles = await _paginationServiceInstance.fetchSinglePage(
        source: _source!,
        urlTemplate: _paginationUrlTemplate!,
        baseUrl: _source!.sourceUrl,
        page: page,
        sortName: _currentSort ?? _source!.sourceName,
      );

      if (articles != null) {
        _networkPageArticles = articles;
        _networkPage = page;
        // 只要有文章就允许继续翻页，避免误杀小页容量站点
        _hasNextNetworkPage = articles.isNotEmpty;
        _error = null; // 清除之前的错误

        // 将获取到的文章保存到数据库（可选，用于缓存）
        if (articles.isNotEmpty) {
          await _repository.insertOrUpdateArticles(articles);
        }

        AppLogger.instance.debug(
          '[RssArticlesProvider] loadNetworkPage: loaded ${articles.length} articles for page $page',
        );
      } else {
        _error = '加载失败，请重试';
        // 仅在"当前无任何内容"时禁用下一页，避免网络抖动导致无法重试
        if (_networkPageArticles.isEmpty) {
          _hasNextNetworkPage = false;
        }
        AppLogger.instance.debug(
          '[RssArticlesProvider] loadNetworkPage: failed to load page $page',
        );
      }
    } catch (e, stackTrace) {
      _error = '加载失败，请重试';
      // 仅在"当前无任何内容"时禁用下一页
      if (_networkPageArticles.isEmpty) {
        _hasNextNetworkPage = false;
      }
      AppLogger.instance.error(
        '[RssArticlesProvider] loadNetworkPage error: $e',
        stackTrace,
      );
    } finally {
      _isLoadingNetworkPage = false;
      notifyListeners();
    }
  }

  /// 加载下一网络页
  Future<void> goToNextNetworkPage() async {
    if (!_hasNextNetworkPage || _isLoadingNetworkPage) return;
    await loadNetworkPage(_networkPage + 1);
  }

  /// 加载上一网络页
  Future<void> goToPreviousNetworkPage() async {
    if (_networkPage <= 1 || _isLoadingNetworkPage) return;
    await loadNetworkPage(_networkPage - 1);
  }

  /// 获取当前应显示的文章列表
  ///
  /// 根据是否处于网络分页模式返回不同的列表
  List<RssArticle> get displayArticles {
    if (_isNetworkPaginationMode) {
      return _networkPageArticles;
    }
    return sortedAndFilteredArticles;
  }
}
