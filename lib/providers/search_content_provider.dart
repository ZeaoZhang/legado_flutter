import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:collection';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/search_content_result.dart';
import 'package:legado_ios/services/search/search_content_service.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';

/// 内容搜索Provider
/// 管理搜索状态、历史、选项等
class SearchContentProvider extends ChangeNotifier {
  final SearchContentService _searchService = SearchContentService();
  final ChapterRepository _chapterRepository = ChapterRepository();

  // 当前书籍
  Book? _currentBook;
  Book? get currentBook => _currentBook;

  // 搜索关键词
  String _searchKeyword = '';
  String get searchKeyword => _searchKeyword;

  // 搜索结果
  final List<SearchContentResult> _results = [];
  late final List<SearchContentResult> results = UnmodifiableListView(_results);
  final _matchedChapters = <int>{};
  int _generation = 0;
  bool _disposed = false;

  // 搜索历史
  List<String> _searchHistory = [];
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  // 搜索状态
  bool _isSearching = false;
  bool get isSearching => _isSearching;

  // 搜索选项
  bool _caseSensitive = false;
  bool get caseSensitive => _caseSensitive;

  bool _useRegex = false;
  bool get useRegex => _useRegex;

  // 搜索进度
  int _totalChapters = 0;
  int get totalChapters => _totalChapters;

  /// 已完成读取的章节数（可搜索、无正文、读取失败之和）。
  int _scannedChapters = 0;
  int get scannedChapters => _scannedChapters;

  /// 实际读取到正文并参与匹配的章节数；在线书籍未缓存章节不计入。
  int _searchedChapters = 0;
  int get searchedChapters => _searchedChapters;

  /// 已完成读取但没有正文的章节（在线未缓存或本地空章）。
  int _uncachedChapters = 0;
  int get uncachedChapters => _uncachedChapters;

  /// 已完成读取但读取/解析失败的章节。
  int _unreadableChapters = 0;
  int get unreadableChapters => _unreadableChapters;

  bool _cancelled = false;

  int get unavailableChapters =>
      (_uncachedChapters + _unreadableChapters).clamp(0, _totalChapters);

  /// 用户取消后未完成读取的章节数。
  int get cancelledChapters => _cancelled
      ? (_totalChapters - _scannedChapters).clamp(0, _totalChapters)
      : 0;

  // 当前正在搜索的章节
  String _currentChapterTitle = '';
  String get currentChapterTitle => _currentChapterTitle;

  // 搜索订阅
  StreamSubscription? _searchSubscription;
  ReadBookProvider? _searchReader;

  // SharedPreferences键
  static const String _historyKey = 'search_content_history';
  static const int _maxHistorySize = 20;

  /// 设置当前书籍
  void setBook(Book book) {
    _currentBook = book;
    notifyListeners();
  }

  /// 开始搜索
  Future<void> startSearch(
    Book book,
    String keyword, {
    ReadBookProvider? reader,
  }) async {
    if (keyword.trim().isEmpty) return;
    _stopSearch();
    final generation = _generation;
    bool cancelled() => generation != _generation;
    _currentBook = book;
    _searchReader = reader;
    _searchKeyword = keyword.trim();
    _results.clear();
    _matchedChapters.clear();
    _isSearching = true;
    _cancelled = false;
    _scannedChapters = _searchedChapters = _totalChapters = 0;
    _uncachedChapters = _unreadableChapters = 0;
    notifyListeners();

    try {
      final chapters =
          reader?.chapters ??
          await _chapterRepository.getChaptersByBookUrl(book.bookUrl);
      if (cancelled()) return;
      _totalChapters = chapters.length;
      _searchSubscription = _searchService
          .searchInRange(
            book,
            chapters,
            _searchKeyword,
            caseSensitive: _caseSensitive,
            useRegex: _useRegex,
            readChapter: reader?.readChapterForSearch,
            cancelled: cancelled,
            onChapterStarted: (chapter) {
              _currentChapterTitle = chapter.title;
              notifyListeners();
            },
            onChapterResult: (chapter, status) {
              _scannedChapters++;
              switch (status) {
                case SearchChapterReadStatus.content:
                  _searchedChapters++;
                  break;
                case SearchChapterReadStatus.empty:
                  _uncachedChapters++;
                  break;
                case SearchChapterReadStatus.unreadable:
                  _unreadableChapters++;
                  break;
              }
              notifyListeners();
            },
          )
          .listen(
            (result) {
              if (cancelled()) return;
              _results.add(result);
              _matchedChapters.add(result.chapterIndex);
              // The next chapter and onDone flush any partial batch.
              if (result.resultIndex == 0 || _results.length % 128 == 0) {
                notifyListeners();
              }
            },
            onDone: () {
              if (cancelled()) return;
              _isSearching = false;
              _cancelled = false;
              _currentChapterTitle = '';
              _searchSubscription = null;
              _searchReader?.clearSearchTextCache();
              _searchReader = null;
              addToHistory(_searchKeyword);
              notifyListeners();
            },
          );
    } catch (e) {
      if (cancelled()) return;
      _isSearching = false;
      notifyListeners();
      AppLogger.instance.debug('启动搜索失败: $e');
    }
  }

  // 章节查询和没有命中的扫描都可能在取消后才返回。
  void _stopSearch() {
    _generation++;
    _searchSubscription?.cancel();
    _searchSubscription = null;
    _isSearching = false;
    _currentChapterTitle = '';
    _searchReader?.clearSearchTextCache();
    _searchReader = null;
  }

  void cancelSearch() {
    if (_isSearching) _cancelled = true;
    _stopSearch();
    notifyListeners();
  }

  void clearResults() {
    _stopSearch();
    _results.clear();
    _matchedChapters.clear();
    _searchKeyword = '';
    _cancelled = false;
    _scannedChapters = _searchedChapters = _totalChapters = 0;
    _uncachedChapters = _unreadableChapters = 0;
    notifyListeners();
  }

  /// 加载搜索历史
  Future<void> loadSearchHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final history = prefs.getStringList(_historyKey) ?? [];
      if (_disposed) return;
      _searchHistory = history;
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('加载搜索历史失败: $e');
    }
  }

  /// 添加到搜索历史
  Future<void> addToHistory(String keyword) async {
    if (keyword.trim().isEmpty) return;

    try {
      // 移除重复项
      _searchHistory.remove(keyword);

      // 添加到最前面
      _searchHistory.insert(0, keyword);

      // 限制历史记录数量
      if (_searchHistory.length > _maxHistorySize) {
        _searchHistory = _searchHistory.sublist(0, _maxHistorySize);
      }

      // 保存到SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_historyKey, _searchHistory);
      if (!_disposed) notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('保存搜索历史失败: $e');
    }
  }

  /// 清空搜索历史
  Future<void> clearHistory() async {
    try {
      _searchHistory.clear();
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_historyKey);
    } catch (e) {
      AppLogger.instance.debug('清空搜索历史失败: $e');
    }
  }

  /// 从历史中移除
  Future<void> removeFromHistory(String keyword) async {
    try {
      _searchHistory.remove(keyword);
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_historyKey, _searchHistory);
    } catch (e) {
      AppLogger.instance.debug('删除搜索历史失败: $e');
    }
  }

  /// 切换大小写敏感
  void toggleCaseSensitive() {
    _caseSensitive = !_caseSensitive;
    notifyListeners();
  }

  /// 切换正则表达式
  void toggleRegex() {
    _useRegex = !_useRegex;
    notifyListeners();
  }

  /// 设置搜索选项
  void setSearchOptions({bool? caseSensitive, bool? useRegex}) {
    if (caseSensitive != null) {
      _caseSensitive = caseSensitive;
    }
    if (useRegex != null) {
      _useRegex = useRegex;
    }
    notifyListeners();
  }

  /// 获取搜索进度百分比（章节扫描进度，不等于有正文可搜的覆盖数）
  double get searchProgress {
    if (_totalChapters == 0) return 0.0;
    return _scannedChapters / _totalChapters;
  }

  bool get _isLocalSearchBook {
    final book = _currentBook;
    if (book == null) return false;
    final url = book.bookUrl.toLowerCase().trim();
    if (url.startsWith('http://') || url.startsWith('https://')) return false;
    return url.startsWith('file://') ||
        book.origin == 'local' ||
        url.endsWith('.txt') ||
        url.endsWith('.epub') ||
        url.endsWith('.pdf');
  }

  /// 明确说明搜索范围，避免把仅搜索缓存章节误报为全书覆盖。
  String get searchScopeDescription {
    if (_currentBook == null) return '';
    return _isLocalSearchBook
        ? '搜索范围：本地书籍全书'
        : '搜索范围：在线书籍仅搜索已缓存章节，未缓存章节不参与搜索';
  }

  /// 实际读取正文的章节覆盖情况。
  String get searchCoverageSummary {
    if (_totalChapters == 0) return '';
    final parts = <String>['已搜索 $_searchedChapters/$_totalChapters 章'];
    if (_uncachedChapters > 0) {
      parts.add(
        _isLocalSearchBook
            ? '$_uncachedChapters 章无正文未参与搜索'
            : '$_uncachedChapters 章未缓存未参与搜索',
      );
    }
    if (_unreadableChapters > 0) {
      parts.add('$_unreadableChapters 章读取失败未参与搜索');
    }
    if (cancelledChapters > 0) {
      parts.add('已取消，$cancelledChapters 章未搜索');
    }
    return parts.join('，');
  }

  /// 获取搜索统计信息
  String get searchStatistics {
    if (_isSearching) {
      return '正在搜索 $_scannedChapters/$_totalChapters 章（已读取 $_searchedChapters 章）';
    }
    if (_results.isEmpty) {
      if (_totalChapters == 0) return '未找到匹配结果';
      return '$searchCoverageSummary，未找到匹配结果';
    }
    final coverage = searchCoverageSummary;
    return '在 ${_matchedChapters.length} 章找到 ${_results.length} 处匹配（$coverage）';
  }

  @override
  void dispose() {
    _disposed = true;
    _stopSearch();
    super.dispose();
  }
}
