import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cancellation_manager.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/services/book_source_service.dart';

/// 排序类型
enum TocSortType {
  normal, // 正序
  reverse, // 倒序
}

/// 筛选类型
enum FilterType {
  all, // 全部
  cached, // 已缓存
  uncached, // 未缓存
}

/// 目录Provider
/// 管理章节目录的状态，包括加载、搜索、排序、筛选、缓存等功能
class TocProvider extends ChangeNotifier {
  final ChapterRepository _chapterRepository;
  final BookRepository _bookRepository;
  final ChapterCacheService _cacheService;
  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;

  /// 请求取消管理器
  final CancellationManager _cancellation = CancellationManager();

  TocProvider({
    ChapterRepository? chapterRepository,
    BookRepository? bookRepository,
    ChapterCacheService? chapterCacheService,
    BookSourceRepository? bookSourceRepository,
    BookSourceService? bookSourceService,
  }) : _chapterRepository =
           chapterRepository ??
           ChapterRepository(databaseService: DatabaseService.instance),
       _bookRepository =
           bookRepository ??
           BookRepository(databaseService: DatabaseService.instance),
       _bookSourceRepository =
           bookSourceRepository ??
           BookSourceRepository(databaseService: DatabaseService.instance),
       _bookSourceService =
           bookSourceService ??
           BookSourceService(
             bookSourceRepository ??
                 BookSourceRepository(
                   databaseService: DatabaseService.instance,
                 ),
           ),
       _cacheService =
           chapterCacheService ??
           ChapterCacheService(
             chapterRepository:
                 chapterRepository ??
                 ChapterRepository(databaseService: DatabaseService.instance),
             bookContentApi: BookContentApi(
               bookSourceRepository:
                   bookSourceRepository ??
                   BookSourceRepository(
                     databaseService: DatabaseService.instance,
                   ),
               bookSourceService: BookSourceService(
                 bookSourceRepository ??
                     BookSourceRepository(
                       databaseService: DatabaseService.instance,
                     ),
               ),
             ),
           );

  // 当前书籍
  Book? _currentBook;
  Book? get currentBook => _currentBook;

  // 章节列表
  List<BookChapter> _allChapters = [];
  List<BookChapter> _filteredChapters = [];
  ChapterNumbering _numbering = ChapterNumbering(const []);
  ChapterNumbering get numbering => _numbering;

  List<BookChapter> get allChapters => _allChapters;
  List<BookChapter> get filteredChapters => _filteredChapters;

  // 排序和筛选状态
  TocSortType _sortType = TocSortType.normal;
  FilterType _filterType = FilterType.all;
  String _searchKeyword = '';

  TocSortType get sortType => _sortType;
  FilterType get filterType => _filterType;
  String get searchKeyword => _searchKeyword;

  bool get isReversed => _sortType == TocSortType.reverse;
  bool get showCachedOnly => _filterType == FilterType.cached;
  bool get showUncachedOnly => _filterType == FilterType.uncached;

  // 当前阅读章节索引
  int? _currentChapterIndex;
  int? get currentChapterIndex => _currentChapterIndex;

  // 缓存统计
  int _totalChapterCount = 0;
  int _cachedChapterCount = 0;
  int _totalCacheSize = 0;

  int get totalChapterCount => _totalChapterCount;
  int get cachedChapterCount => _cachedChapterCount;
  int get totalCacheSize => _totalCacheSize;

  // 加载状态
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // 批量缓存状态
  bool _isCaching = false;
  int _cachingCurrent = 0;
  int _cachingTotal = 0;
  String? _cachingChapterTitle;
  String? _cacheCancelToken;

  bool get isCaching => _isCaching;
  int get cachingCurrent => _cachingCurrent;
  int get cachingTotal => _cachingTotal;
  String? get cachingChapterTitle => _cachingChapterTitle;

  /// 加载章节列表
  Future<void> loadChapters(String bookUrl) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // 加载书籍信息
      _currentBook = await _bookRepository.getBookByUrl(bookUrl);
      if (_currentBook == null) {
        throw Exception('书籍不存在');
      }

      // Standalone TOC actions refer to canonical chapter indices.
      _allChapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
      _numbering = ChapterNumbering(_allChapters);
      final book = _currentBook!;
      final reverse = await readTocReversed(book);
      _currentChapterIndex = reverse && _allChapters.isNotEmpty
          ? _allChapters.length - 1 - book.durChapterIndex
          : book.durChapterIndex;
      final title = book.durChapterTitle;
      if (title != null &&
          _allChapters.isNotEmpty &&
          (_currentChapterIndex! < 0 ||
              _currentChapterIndex! >= _allChapters.length ||
              _allChapters[_currentChapterIndex!].title != title)) {
        final match = matchChapter(
          title,
          _allChapters,
          reversed: false,
          oldIndex: _currentChapterIndex,
        );
        _currentChapterIndex = match.ambiguous ? null : match.index;
      }

      // 应用筛选和排序
      final index = _currentChapterIndex;
      if (index != null &&
          index >= 0 &&
          index < _allChapters.length &&
          _allChapters[index].isSectionHeader) {
        _currentChapterIndex =
            readableRow(_allChapters, index, backwards: reverse) ??
            readableRow(_allChapters, index, backwards: !reverse);
      }
      _applyFilterAndSort();

      // 加载缓存统计
      await _loadCacheStats();

      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _errorMessage = '加载章节失败: $e';
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 刷新章节列表（从书源重新获取）
  ///
  /// [forceRefresh] 是否强制从书源拉取（默认 true）
  /// - true: 从书源获取完整目录后替换本地章节
  /// - false: 仅从数据库重新加载
  Future<void> refreshChapters({bool forceRefresh = true}) async {
    if (_currentBook == null) return;

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      if (forceRefresh && !_isLocalBook(_currentBook!)) {
        // 从书源重新获取章节列表
        await _refreshFromSource();
      } else {
        // 仅从数据库重新加载
        await loadChapters(_currentBook!.bookUrl);
      }
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) return;
      _errorMessage = '刷新章节失败: $e';
      AppLogger.instance.error('刷新章节失败: $e');
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 从书源重新获取章节列表
  Future<void> _refreshFromSource() async {
    if (_currentBook == null) return;

    final book = _currentBook!;
    final token = _cancellation.createToken('toc-refresh');

    // 获取书源
    final BookSource? source = await _bookSourceRepository.getBookSourceByUrl(
      book.origin,
    );
    if (token.isCancelled) return;
    if (source == null) {
      throw Exception('找不到书源: ${book.originName}');
    }
    AppLogger.instance.debug('[TocProvider] 从书源刷新章节: ${book.name}');

    // 从书源获取完整目录
    final newChapters = await _bookSourceService.getChapterList(
      source,
      book,
      cancelToken: token,
    );
    if (token.isCancelled || _currentBook?.bookUrl != book.bookUrl) return;

    if (newChapters.isEmpty) {
      throw Exception('获取章节列表为空');
    }

    final reversed = await readTocReversed(book);
    final updatedBook = await _chapterRepository.replaceToc(
      book,
      newChapters,
      cancelToken: token,
      reversed: reversed,
    );
    if (token.isCancelled || _currentBook?.bookUrl != book.bookUrl) return;
    _currentBook = updatedBook;
    _currentChapterIndex = reversed
        ? newChapters.length - 1 - updatedBook.durChapterIndex
        : updatedBook.durChapterIndex;
    _allChapters = await _chapterRepository.getChaptersByBookUrl(book.bookUrl);
    _numbering = ChapterNumbering(_allChapters);
    _applyFilterAndSort();
    await _loadCacheStats();
    _isLoading = false;
    notifyListeners();
  }

  /// 搜索章节
  void searchChapters(String keyword) {
    _searchKeyword = keyword.trim();
    _applyFilterAndSort();
    notifyListeners();
  }

  /// 切换排序方式
  void toggleSort() {
    _sortType = _sortType == TocSortType.normal
        ? TocSortType.reverse
        : TocSortType.normal;
    _applyFilterAndSort();
    notifyListeners();
  }

  /// 设置排序方式
  void setSortType(TocSortType sortType) {
    if (_sortType != sortType) {
      _sortType = sortType;
      _applyFilterAndSort();
      notifyListeners();
    }
  }

  /// 设置筛选类型
  void setFilterType(FilterType filterType) {
    if (_filterType != filterType) {
      _filterType = filterType;
      _applyFilterAndSort();
      notifyListeners();
    }
  }

  /// 应用筛选和排序
  void _applyFilterAndSort() {
    Iterable<BookChapter> chapters = _allChapters;

    // 搜索筛选
    if (_searchKeyword.isNotEmpty) {
      final query = _searchKeyword.toLowerCase();
      final positions = chapterNumberPositions(query, _allChapters);
      chapters = positions == null
          ? chapters.where(
              (chapter) =>
                  chapter.getDisplayTitle().toLowerCase().contains(query),
            )
          : positions.map((i) => _allChapters[i]);
    }

    // 缓存状态筛选
    switch (_filterType) {
      case FilterType.cached:
        chapters = chapters.where((chapter) => chapter.isCached);
        break;
      case FilterType.uncached:
        chapters = chapters.where((chapter) => !chapter.isCached);
        break;
      case FilterType.all:
        // 显示全部，不筛选
        break;
    }

    // 排序
    final matches = chapters.toList();
    _filteredChapters = isReversed ? matches.reversed.toList() : matches;
  }

  /// 加载缓存统计信息
  Future<void> _loadCacheStats() async {
    if (_currentBook == null) return;

    try {
      final stats = await _chapterRepository.getCacheStats(
        _currentBook!.bookUrl,
      );
      _totalChapterCount = stats['totalCount'] ?? 0;
      _cachedChapterCount = stats['cachedCount'] ?? 0;
      _totalCacheSize = stats['totalSize'] ?? 0;
    } catch (e) {
      AppLogger.instance.debug('加载缓存统计失败: $e');
    }
  }

  /// 缓存单个章节
  Future<bool> cacheChapter(BookChapter chapter) async {
    if (_currentBook == null) return false;

    try {
      // 获取下一章URL（用于多页内容边界检测）
      String? nextChapterUrl;
      final current = _allChapters.indexWhere((c) => c.index == chapter.index);
      if (current >= 0) {
        final next = readableRow(_allChapters, current + 1);
        if (next != null) nextChapterUrl = _allChapters[next].url;
      }

      final success = await _cacheService.cacheChapter(
        _currentBook!,
        chapter,
        nextChapterUrl: nextChapterUrl,
      );

      if (success) {
        // 更新章节缓存状态
        final index = _allChapters.indexWhere((c) => c.index == chapter.index);
        if (index != -1) {
          _allChapters[index] = chapter.copyWith(isCached: true);
        }

        // 重新应用筛选
        _applyFilterAndSort();

        // 更新缓存统计
        await _loadCacheStats();

        notifyListeners();
      }

      return success;
    } catch (e) {
      AppLogger.instance.debug('缓存章节失败: $e');
      return false;
    }
  }

  /// 批量缓存章节
  Future<int> cacheChaptersRange(int startIndex, int endIndex) async {
    if (_currentBook == null) return 0;

    _isCaching = true;
    _cachingCurrent = 0;
    _cachingTotal = endIndex - startIndex + 1;
    _cacheCancelToken = _cacheService.createCancelToken();
    notifyListeners();

    try {
      final successCount = await _cacheService.cacheChaptersRange(
        _currentBook!,
        startIndex,
        endIndex,
        onProgress: (current, total, chapterTitle) {
          _cachingCurrent = current;
          _cachingTotal = total;
          _cachingChapterTitle = chapterTitle;
          notifyListeners();
        },
        cancelToken: _cacheCancelToken,
      );

      // 重新加载章节列表以更新缓存状态
      await loadChapters(_currentBook!.bookUrl);

      return successCount;
    } finally {
      _isCaching = false;
      _cacheCancelToken = null;
      notifyListeners();
    }
  }

  /// 从当前章节开始缓存指定数量的章节
  Future<int> cacheFromCurrentChapter(int count) async {
    if (_currentBook == null || _currentChapterIndex == null) return 0;

    final startIndex = _currentChapterIndex!;
    final endIndex = (startIndex + count - 1).clamp(0, _totalChapterCount - 1);

    return await cacheChaptersRange(startIndex, endIndex);
  }

  /// 取消批量缓存
  void cancelCaching() {
    if (_cacheCancelToken != null) {
      _cacheService.cancelCache(_cacheCancelToken!);
    }
  }

  /// 清除单个章节缓存
  Future<bool> clearChapterCache(BookChapter chapter) async {
    if (_currentBook == null) return false;

    try {
      final success = await _cacheService.clearChapterCache(
        _currentBook!.bookUrl,
        chapter.index,
      );

      if (success) {
        // 更新章节缓存状态
        final index = _allChapters.indexWhere((c) => c.index == chapter.index);
        if (index != -1) {
          _allChapters[index] = chapter.copyWith(isCached: false);
        }

        // 重新应用筛选
        _applyFilterAndSort();

        // 更新缓存统计
        await _loadCacheStats();

        notifyListeners();
      }

      return success;
    } catch (e) {
      AppLogger.instance.debug('清除章节缓存失败: $e');
      return false;
    }
  }

  /// 清除所有缓存
  Future<int> clearAllCache() async {
    if (_currentBook == null) return 0;

    try {
      final clearCount = await _cacheService.clearAllCache(
        _currentBook!.bookUrl,
      );

      // 重新加载章节列表以更新缓存状态
      await loadChapters(_currentBook!.bookUrl);

      return clearCount;
    } catch (e) {
      AppLogger.instance.debug('清除所有缓存失败: $e');
      return 0;
    }
  }

  /// 清除当前章节之前的缓存
  Future<int> clearCacheBeforeCurrent() async {
    if (_currentBook == null || _currentChapterIndex == null) return 0;
    if (_currentChapterIndex! <= 0) return 0;

    return await _cacheService.clearCacheRange(
      _currentBook!.bookUrl,
      0,
      _currentChapterIndex! - 1,
    );
  }

  /// 获取章节在筛选列表中的位置
  int? getChapterPositionInFilteredList(int chapterIndex) {
    return _filteredChapters.indexWhere((c) => c.index == chapterIndex);
  }

  /// 更新当前阅读章节
  void updateCurrentChapterIndex(int index) {
    _currentChapterIndex = index;
    notifyListeners();
  }

  /// 取消所有进行中的操作
  void cancelAllOperations() {
    // 取消缓存操作
    if (_cacheCancelToken != null) {
      _cacheService.cancelCache(_cacheCancelToken!);
    }
    // 取消其他网络请求
    _cancellation.cancelAll(reason: 'User cancelled');
    _isCaching = false;
    _isLoading = false;
    notifyListeners();
  }

  /// 清空状态
  void clear() {
    // 取消所有进行中的操作
    cancelAllOperations();

    _currentBook = null;
    _allChapters = [];
    _numbering = ChapterNumbering(_allChapters);
    _filteredChapters = [];
    _sortType = TocSortType.normal;
    _filterType = FilterType.all;
    _searchKeyword = '';
    _currentChapterIndex = null;
    _totalChapterCount = 0;
    _cachedChapterCount = 0;
    _totalCacheSize = 0;
    _isLoading = false;
    _errorMessage = null;
    _isCaching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    // 取消所有进行中的操作
    cancelAllOperations();
    super.dispose();
  }

  /// 判断是否为本地书籍
  bool _isLocalBook(Book book) {
    final url = book.bookUrl.toLowerCase();
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return false;
    }
    return book.origin == 'local' ||
        url.endsWith('.txt') ||
        url.endsWith('.epub') ||
        url.endsWith('.pdf');
  }
}
