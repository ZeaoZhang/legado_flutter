import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart'; // Import BookRepository
import 'package:legado_ios/services/database/database_service.dart'; // Import DatabaseService

/// 书签排序类型
enum BookmarkSortType {
  /// 按时间降序（最新在前）
  timeDesc,

  /// 按时间升序（最早在前）
  timeAsc,

  /// 按章节升序
  chapterAsc,

  /// 按章节降序
  chapterDesc,
}

/// 书签Provider
/// 负责书签的状态管理和业务逻辑
class BookmarkProvider extends ChangeNotifier {
  final BookmarkRepository _repository;

  BookmarkProvider({required DatabaseService databaseService})
    : _repository = BookmarkRepository(
        bookRepository: BookRepository(databaseService: databaseService),
      );

  // 当前显示的书签列表
  List<Bookmark> _bookmarks = [];
  List<Bookmark> get bookmarks => _bookmarks;

  // 加载状态
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  // 错误信息
  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // 当前排序类型
  BookmarkSortType _sortType = BookmarkSortType.timeDesc;
  BookmarkSortType get sortType => _sortType;

  // 当前筛选的书籍
  String? _currentBookName;
  String? _currentBookAuthor;

  // 搜索关键词
  String _searchKeyword = '';
  String get searchKeyword => _searchKeyword;

  // 多选模式
  bool _isSelectionMode = false;
  bool get isSelectionMode => _isSelectionMode;

  // 选中的书签
  final Set<int> _selectedBookmarkIds = {};
  Set<int> get selectedBookmarkIds => _selectedBookmarkIds;

  /// 加载书签列表
  ///
  /// [bookName] 书名（可选，为空则加载所有书签）
  /// [bookAuthor] 作者（可选）
  Future<void> loadBookmarks({String? bookName, String? bookAuthor}) async {
    _setLoading(true);
    _clearError();

    try {
      _currentBookName = bookName;
      _currentBookAuthor = bookAuthor;

      List<Bookmark> bookmarks;

      if (_searchKeyword.isNotEmpty) {
        // 搜索模式
        bookmarks = await _repository.searchBookmarks(
          bookName: bookName,
          bookAuthor: bookAuthor,
          keyword: _searchKeyword,
        );
      } else {
        // 正常加载
        bookmarks = await _repository.getBookmarks(
          bookName: bookName,
          bookAuthor: bookAuthor,
        );
      }

      _bookmarks = bookmarks;
      _sortBookmarks();
    } catch (e) {
      _setError('加载书签失败: $e');
      AppLogger.instance.debug('[BookmarkProvider] 加载书签失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// 添加书签
  ///
  /// [bookmark] 书签对象
  /// Returns: 是否添加成功
  Future<bool> addBookmark(Bookmark bookmark) async {
    _clearError();

    try {
      // 检查是否已存在相同位置的书签
      final existing = await _repository.findBookmark(
        bookName: bookmark.bookName,
        bookAuthor: bookmark.bookAuthor,
        chapterIndex: bookmark.chapterIndex,
        chapterPos: bookmark.chapterPos,
      );

      if (existing != null) {
        _setError('该位置已有书签');
        return false;
      }

      await _repository.insertBookmark(bookmark);

      // 如果当前显示的是该书的书签，则重新加载
      if (_shouldReloadAfterChange(bookmark)) {
        await loadBookmarks(
          bookName: _currentBookName,
          bookAuthor: _currentBookAuthor,
        );
      }

      AppLogger.instance.debug(
        '[BookmarkProvider] 添加书签成功: ${bookmark.chapterName}',
      );
      return true;
    } catch (e) {
      _setError('添加书签失败: $e');
      AppLogger.instance.debug('[BookmarkProvider] 添加书签失败: $e');
      return false;
    }
  }

  /// 更新书签
  ///
  /// [bookmark] 书签对象
  /// Returns: 是否更新成功
  Future<bool> updateBookmark(Bookmark bookmark) async {
    _clearError();

    try {
      await _repository.updateBookmark(bookmark);

      // 更新本地列表中的书签
      final index = _bookmarks.indexWhere((b) => b.time == bookmark.time);
      if (index != -1) {
        _bookmarks[index] = bookmark;
        notifyListeners();
      }

      AppLogger.instance.debug(
        '[BookmarkProvider] 更新书签成功: ${bookmark.chapterName}',
      );
      return true;
    } catch (e) {
      _setError('更新书签失败: $e');
      AppLogger.instance.debug('[BookmarkProvider] 更新书签失败: $e');
      return false;
    }
  }

  /// 删除书签
  ///
  /// [time] 书签时间戳
  /// Returns: 是否删除成功
  Future<bool> deleteBookmark(int time) async {
    _clearError();

    try {
      await _repository.deleteBookmark(time);

      // 从本地列表中移除
      _bookmarks.removeWhere((b) => b.time == time);
      _selectedBookmarkIds.remove(time);

      notifyListeners();
      AppLogger.instance.debug('[BookmarkProvider] 删除书签成功: $time');
      return true;
    } catch (e) {
      _setError('删除书签失败: $e');
      AppLogger.instance.debug('[BookmarkProvider] 删除书签失败: $e');
      return false;
    }
  }

  /// 批量删除选中的书签
  ///
  /// Returns: 删除的书签数量
  Future<int> deleteSelectedBookmarks() async {
    if (_selectedBookmarkIds.isEmpty) return 0;

    _clearError();

    try {
      final count = await _repository.deleteBookmarks(
        _selectedBookmarkIds.toList(),
      );

      // 从本地列表中移除
      _bookmarks.removeWhere((b) => _selectedBookmarkIds.contains(b.time));
      _selectedBookmarkIds.clear();
      _isSelectionMode = false;

      notifyListeners();
      AppLogger.instance.debug('[BookmarkProvider] 批量删除书签成功: $count 个');
      return count;
    } catch (e) {
      _setError('批量删除书签失败: $e');
      AppLogger.instance.debug('[BookmarkProvider] 批量删除书签失败: $e');
      return 0;
    }
  }

  /// 删除所有书签（当前筛选条件下的）
  Future<int> deleteAllBookmarks() async {
    _clearError();

    try {
      int count;

      if (_currentBookName != null && _currentBookAuthor != null) {
        // 删除指定书籍的所有书签
        count = await _repository.deleteBookmarksByBook(
          _currentBookName!,
          _currentBookAuthor!,
        );
      } else {
        // 删除所有书签
        count = await _repository.clearAllBookmarks();
      }

      _bookmarks.clear();
      _selectedBookmarkIds.clear();
      _isSelectionMode = false;

      notifyListeners();
      AppLogger.instance.debug('[BookmarkProvider] 删除所有书签成功: $count 个');
      return count;
    } catch (e) {
      _setError('删除所有书签失败: $e');
      AppLogger.instance.debug('[BookmarkProvider] 删除所有书签失败: $e');
      return 0;
    }
  }

  /// 搜索书签
  ///
  /// [keyword] 搜索关键词
  Future<void> searchBookmarks(String keyword) async {
    _searchKeyword = keyword;
    await loadBookmarks(
      bookName: _currentBookName,
      bookAuthor: _currentBookAuthor,
    );
  }

  /// 清除搜索
  Future<void> clearSearch() async {
    _searchKeyword = '';
    await loadBookmarks(
      bookName: _currentBookName,
      bookAuthor: _currentBookAuthor,
    );
  }

  /// 改变排序方式
  void changeSortType(BookmarkSortType sortType) {
    if (_sortType == sortType) return;

    _sortType = sortType;
    _sortBookmarks();
    notifyListeners();
  }

  /// 排序书签
  void _sortBookmarks() {
    switch (_sortType) {
      case BookmarkSortType.timeDesc:
        _bookmarks.sort((a, b) => b.time.compareTo(a.time));
        break;
      case BookmarkSortType.timeAsc:
        _bookmarks.sort((a, b) => a.time.compareTo(b.time));
        break;
      case BookmarkSortType.chapterAsc:
        _bookmarks.sort((a, b) => a.chapterIndex.compareTo(b.chapterIndex));
        break;
      case BookmarkSortType.chapterDesc:
        _bookmarks.sort((a, b) => b.chapterIndex.compareTo(a.chapterIndex));
        break;
    }
  }

  /// 进入/退出选择模式
  void toggleSelectionMode() {
    _isSelectionMode = !_isSelectionMode;
    if (!_isSelectionMode) {
      _selectedBookmarkIds.clear();
    }
    notifyListeners();
  }

  /// 选择/取消选择书签
  void toggleBookmarkSelection(int time) {
    if (_selectedBookmarkIds.contains(time)) {
      _selectedBookmarkIds.remove(time);
    } else {
      _selectedBookmarkIds.add(time);
    }
    notifyListeners();
  }

  /// 全选/取消全选
  void toggleSelectAll() {
    if (_selectedBookmarkIds.length == _bookmarks.length) {
      _selectedBookmarkIds.clear();
    } else {
      _selectedBookmarkIds.clear();
      _selectedBookmarkIds.addAll(_bookmarks.map((b) => b.time));
    }
    notifyListeners();
  }

  /// 获取书签数量
  int get bookmarkCount => _bookmarks.length;

  /// 获取选中的书签数量
  int get selectedCount => _selectedBookmarkIds.length;

  /// 是否全选
  bool get isAllSelected =>
      _bookmarks.isNotEmpty && _selectedBookmarkIds.length == _bookmarks.length;

  /// 检查书签是否被选中
  bool isBookmarkSelected(int time) => _selectedBookmarkIds.contains(time);

  /// 检查是否需要重新加载（书签变更后）
  bool _shouldReloadAfterChange(Bookmark bookmark) {
    if (_currentBookName == null && _currentBookAuthor == null) {
      // 显示所有书签
      return true;
    }

    return bookmark.bookName == _currentBookName &&
        bookmark.bookAuthor == _currentBookAuthor;
  }

  /// 设置加载状态
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  /// 设置错误信息
  void _setError(String message) {
    _errorMessage = message;
    notifyListeners();
  }

  /// 清除错误信息
  void _clearError() {
    _errorMessage = null;
  }

  /// 获取书签统计信息
  Future<Map<String, int>> getBookmarkStats() async {
    try {
      return await _repository.getBookmarkStats();
    } catch (e) {
      AppLogger.instance.debug('[BookmarkProvider] 获取书签统计失败: $e');
      return {'total': 0, 'withContent': 0, 'recent': 0, 'books': 0};
    }
  }

  /// 清理资源
  @override
  void dispose() {
    _bookmarks.clear();
    _selectedBookmarkIds.clear();
    super.dispose();
  }
}
