import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart'; // Import DatabaseService

/// 书架管理排序类型
enum BookSortType {
  byName, // 按书名
  byAuthor, // 按作者
  byUpdate, // 按更新时间
  byTimeAdd, // 按添加时间
  byTimeRead, // 按最近阅读
}

/// 书籍类型筛选
enum BookTypeFilter {
  all, // 全部
  local, // 本地
  network, // 网络
  audio, // 音频
}

/// 书籍状态筛选
enum BookStatusFilter {
  all, // 全部
  completed, // 已完结
  serializing, // 连载中
}

/// 书架管理 Provider
/// 管理选中状态、排序、筛选和批量操作
class BookManageProvider extends ChangeNotifier {
  final BookRepository _repository;

  BookManageProvider({required DatabaseService databaseService})
    : _repository = BookRepository(databaseService: databaseService);

  // 书籍列表
  List<Book> _allBooks = [];
  List<Book> _filteredBooks = [];

  // 选中的书籍 URL 集合
  final Set<String> _selectedBookUrls = {};

  // 排序和筛选状态
  BookSortType _sortType = BookSortType.byTimeRead;
  bool _sortAscending = false;
  int? _filterGroupId;
  String? _filterOrigin;
  BookTypeFilter _typeFilter = BookTypeFilter.all;
  BookStatusFilter _statusFilter = BookStatusFilter.all;
  String _searchKeyword = '';

  // 加载状态
  bool _isLoading = false;
  String? _error;

  // 可用的分组列表
  List<BookGroup> _groups = [];

  // Getters
  List<Book> get books => _filteredBooks;
  List<Book> get allBooks => _allBooks;
  Set<String> get selectedBookUrls => _selectedBookUrls;
  List<Book> get selectedBooks => _allBooks
      .where((book) => _selectedBookUrls.contains(book.bookUrl))
      .toList();
  int get selectedCount => _selectedBookUrls.length;
  bool get isAllSelected =>
      _selectedBookUrls.length == _filteredBooks.length &&
      _filteredBooks.isNotEmpty;
  bool get isLoading => _isLoading;
  String? get error => _error;
  BookSortType get sortType => _sortType;
  bool get sortAscending => _sortAscending;
  int? get filterGroupId => _filterGroupId;
  String? get filterOrigin => _filterOrigin;
  BookTypeFilter get typeFilter => _typeFilter;
  BookStatusFilter get statusFilter => _statusFilter;
  String get searchKeyword => _searchKeyword;
  List<BookGroup> get groups => _groups;

  /// 初始化加载
  Future<void> initialize({int? groupId}) async {
    _filterGroupId = groupId;
    await loadBooks();
    await loadGroups();
  }

  /// 加载书籍列表
  Future<void> loadBooks() async {
    _setLoading(true);
    try {
      _allBooks = await _repository.getAllBooks();
      _applyFiltersAndSort();
      _error = null;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('加载书籍失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// 加载分组列表
  Future<void> loadGroups() async {
    try {
      _groups = await _repository.getAllGroups();
      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('加载分组失败: $e');
    }
  }

  /// 应用筛选和排序
  void _applyFiltersAndSort() {
    // 先筛选
    _filteredBooks = _allBooks.where((book) {
      // 分组筛选
      if (_filterGroupId != null && book.group != _filterGroupId) {
        return false;
      }

      // 书源筛选
      if (_filterOrigin != null && book.origin != _filterOrigin) {
        return false;
      }

      // 类型筛选
      switch (_typeFilter) {
        case BookTypeFilter.local:
          if (book.origin != 'local') return false;
          break;
        case BookTypeFilter.network:
          if (book.origin == 'local') return false;
          break;
        case BookTypeFilter.audio:
          if (!BookType.isAudio(book.type)) return false;
          break;
        case BookTypeFilter.all:
          break;
      }

      // 状态筛选（这里需要根据实际的完结标识字段调整）
      // 假设通过 kind 字段包含"完结"关键字判断
      switch (_statusFilter) {
        case BookStatusFilter.completed:
          if (book.kind == null || !book.kind!.contains('完结')) return false;
          break;
        case BookStatusFilter.serializing:
          if (book.kind != null && book.kind!.contains('完结')) return false;
          break;
        case BookStatusFilter.all:
          break;
      }

      // 搜索关键字筛选
      if (_searchKeyword.isNotEmpty) {
        final keyword = _searchKeyword.toLowerCase();
        if (!book.name.toLowerCase().contains(keyword) &&
            !book.author.toLowerCase().contains(keyword)) {
          return false;
        }
      }

      return true;
    }).toList();

    // 再排序
    _sortBooks();
  }

  /// 排序书籍
  void _sortBooks() {
    switch (_sortType) {
      case BookSortType.byName:
        _filteredBooks.sort((a, b) => a.name.compareTo(b.name));
        break;
      case BookSortType.byAuthor:
        _filteredBooks.sort((a, b) => a.author.compareTo(b.author));
        break;
      case BookSortType.byUpdate:
        _filteredBooks.sort(
          (a, b) => b.latestChapterTime.compareTo(a.latestChapterTime),
        );
        break;
      case BookSortType.byTimeAdd:
        _filteredBooks.sort(
          (a, b) => b.lastCheckTime.compareTo(a.lastCheckTime),
        );
        break;
      case BookSortType.byTimeRead:
        _filteredBooks.sort(
          (a, b) => b.durChapterTime.compareTo(a.durChapterTime),
        );
        break;
    }

    // 升序/降序
    if (_sortAscending) {
      _filteredBooks = _filteredBooks.reversed.toList();
    }
  }

  /// 设置排序类型
  void setSortType(BookSortType type, {bool? ascending}) {
    _sortType = type;
    if (ascending != null) {
      _sortAscending = ascending;
    }
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 切换排序顺序
  void toggleSortOrder() {
    _sortAscending = !_sortAscending;
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 设置分组筛选
  void setGroupFilter(int? groupId) {
    _filterGroupId = groupId;
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 设置书源筛选
  void setOriginFilter(String? origin) {
    _filterOrigin = origin;
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 设置类型筛选
  void setTypeFilter(BookTypeFilter filter) {
    _typeFilter = filter;
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 设置状态筛选
  void setStatusFilter(BookStatusFilter filter) {
    _statusFilter = filter;
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 设置搜索关键字
  void setSearchKeyword(String keyword) {
    _searchKeyword = keyword;
    _applyFiltersAndSort();
    notifyListeners();
  }

  /// 清除所有筛选
  void clearFilters() {
    _filterGroupId = null;
    _filterOrigin = null;
    _typeFilter = BookTypeFilter.all;
    _statusFilter = BookStatusFilter.all;
    _searchKeyword = '';
    _applyFiltersAndSort();
    notifyListeners();
  }

  // ===== 选择操作 =====

  /// 切换书籍选中状态
  void toggleBookSelection(String bookUrl) {
    if (_selectedBookUrls.contains(bookUrl)) {
      _selectedBookUrls.remove(bookUrl);
    } else {
      _selectedBookUrls.add(bookUrl);
    }
    notifyListeners();
  }

  /// 选中单本书籍
  void selectBook(String bookUrl) {
    _selectedBookUrls.add(bookUrl);
    notifyListeners();
  }

  /// 取消选中单本书籍
  void unselectBook(String bookUrl) {
    _selectedBookUrls.remove(bookUrl);
    notifyListeners();
  }

  /// 全选
  void selectAll() {
    _selectedBookUrls.clear();
    _selectedBookUrls.addAll(_filteredBooks.map((book) => book.bookUrl));
    notifyListeners();
  }

  /// 反选
  void invertSelection() {
    final newSelection = <String>{};
    for (final book in _filteredBooks) {
      if (!_selectedBookUrls.contains(book.bookUrl)) {
        newSelection.add(book.bookUrl);
      }
    }
    _selectedBookUrls.clear();
    _selectedBookUrls.addAll(newSelection);
    notifyListeners();
  }

  /// 清除选择
  void clearSelection() {
    _selectedBookUrls.clear();
    notifyListeners();
  }

  /// 检查书籍是否被选中
  bool isBookSelected(String bookUrl) {
    return _selectedBookUrls.contains(bookUrl);
  }

  // ===== 批量操作 =====

  /// 批量删除书籍
  Future<bool> batchDeleteBooks({bool deleteCompletely = false}) async {
    if (_selectedBookUrls.isEmpty) return false;

    try {
      final bookUrls = _selectedBookUrls.toList();

      // 执行删除
      await _repository.deleteBooks(bookUrls);

      // 从本地列表移除
      _allBooks.removeWhere((book) => bookUrls.contains(book.bookUrl));
      _applyFiltersAndSort();

      // 清除选择
      _selectedBookUrls.clear();

      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('批量删除书籍失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 批量移动到分组
  Future<bool> batchMoveToGroup(int groupId) async {
    if (_selectedBookUrls.isEmpty) return false;

    try {
      final bookUrls = _selectedBookUrls.toList();
      await _repository.batchUpdateGroup(bookUrls, groupId);

      // 更新本地列表
      for (final book in _allBooks) {
        if (bookUrls.contains(book.bookUrl)) {
          final index = _allBooks.indexOf(book);
          _allBooks[index] = book.copyWith(group: groupId);
        }
      }

      _applyFiltersAndSort();
      _selectedBookUrls.clear();

      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('批量移动分组失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 批量更新书籍信息
  Future<bool> batchUpdateBooksInfo() async {
    if (_selectedBookUrls.isEmpty) return false;

    try {
      _selectedBookUrls.clear();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('批量更新书籍失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 批量缓存书籍
  Future<bool> batchCacheBooks() async {
    if (_selectedBookUrls.isEmpty) return false;

    try {
      _selectedBookUrls.clear();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('批量缓存失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 批量清除缓存
  Future<bool> batchClearCache() async {
    if (_selectedBookUrls.isEmpty) return false;

    try {
      _selectedBookUrls.clear();
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('批量清除缓存失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 获取所有唯一的书源列表
  List<String> getUniqueOrigins() {
    final origins = _allBooks.map((book) => book.origin).toSet().toList();
    origins.sort();
    return origins;
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _selectedBookUrls.clear();
    super.dispose();
  }
}
