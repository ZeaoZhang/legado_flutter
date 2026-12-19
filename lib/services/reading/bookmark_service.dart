import 'dart:async';
import 'dart:convert';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书签排序类型
enum BookmarkSortType {
  createTime, // 按创建时间排序
  bookName, // 按书籍名称排序
  chapterIndex, // 按章节索引排序
}

/// 书签过滤配置
class BookmarkFilter {
  final String? bookName;
  final String? bookAuthor;
  final String? searchText;
  final DateTime? startDate;
  final DateTime? endDate;

  const BookmarkFilter({
    this.bookName,
    this.bookAuthor,
    this.searchText,
    this.startDate,
    this.endDate,
  });
}

/// 书签管理服务
class BookmarkService {
  final Map<int, Bookmark> _bookmarks = {};
  final StreamController<List<Bookmark>> _bookmarksController =
      StreamController.broadcast();
  final BookmarkRepository _repository; // Injected

  BookmarkService({required BookmarkRepository bookmarkRepository})
    : _repository = bookmarkRepository {
    _loadBookmarks();
  }

  /// 书签列表变化流
  Stream<List<Bookmark>> get bookmarksStream => _bookmarksController.stream;

  /// 获取所有书签
  List<Bookmark> getAllBookmarks({
    BookmarkSortType sortType = BookmarkSortType.createTime,
    bool ascending = false,
  }) {
    final bookmarks = _bookmarks.values.toList();

    // 排序
    switch (sortType) {
      case BookmarkSortType.createTime:
        bookmarks.sort(
          (a, b) =>
              ascending ? a.time.compareTo(b.time) : b.time.compareTo(a.time),
        );
        break;
      case BookmarkSortType.bookName:
        bookmarks.sort(
          (a, b) => ascending
              ? a.bookName.compareTo(b.bookName)
              : b.bookName.compareTo(a.bookName),
        );
        break;
      case BookmarkSortType.chapterIndex:
        bookmarks.sort(
          (a, b) => ascending
              ? a.chapterIndex.compareTo(b.chapterIndex)
              : b.chapterIndex.compareTo(a.chapterIndex),
        );
        break;
    }

    return bookmarks;
  }

  /// 根据书籍获取书签
  List<Bookmark> getBookmarksByBook(String bookName, String bookAuthor) {
    return _bookmarks.values
        .where(
          (bookmark) =>
              bookmark.bookName == bookName &&
              bookmark.bookAuthor == bookAuthor,
        )
        .toList()
      ..sort((a, b) => a.chapterIndex.compareTo(b.chapterIndex));
  }

  /// 过滤书签
  List<Bookmark> filterBookmarks(
    BookmarkFilter filter, {
    BookmarkSortType sortType = BookmarkSortType.createTime,
    bool ascending = false,
  }) {
    List<Bookmark> filtered = _bookmarks.values.toList();

    // 应用过滤条件
    if (filter.bookName != null) {
      filtered = filtered
          .where((b) => b.bookName.contains(filter.bookName!))
          .toList();
    }

    if (filter.bookAuthor != null) {
      filtered = filtered
          .where((b) => b.bookAuthor.contains(filter.bookAuthor!))
          .toList();
    }

    if (filter.searchText != null && filter.searchText!.isNotEmpty) {
      final searchLower = filter.searchText!.toLowerCase();
      filtered = filtered
          .where(
            (b) =>
                b.bookText.toLowerCase().contains(searchLower) ||
                b.content.toLowerCase().contains(searchLower) ||
                b.chapterName.toLowerCase().contains(searchLower),
          )
          .toList();
    }

    if (filter.startDate != null) {
      filtered = filtered
          .where(
            (b) =>
                b.createdTime.isAfter(filter.startDate!) ||
                b.createdTime.isAtSameMomentAs(filter.startDate!),
          )
          .toList();
    }

    if (filter.endDate != null) {
      filtered = filtered
          .where(
            (b) =>
                b.createdTime.isBefore(filter.endDate!) ||
                b.createdTime.isAtSameMomentAs(filter.endDate!),
          )
          .toList();
    }

    // 排序
    switch (sortType) {
      case BookmarkSortType.createTime:
        filtered.sort(
          (a, b) =>
              ascending ? a.time.compareTo(b.time) : b.time.compareTo(a.time),
        );
        break;
      case BookmarkSortType.bookName:
        filtered.sort(
          (a, b) => ascending
              ? a.bookName.compareTo(b.bookName)
              : b.bookName.compareTo(a.bookName),
        );
        break;
      case BookmarkSortType.chapterIndex:
        filtered.sort(
          (a, b) => ascending
              ? a.chapterIndex.compareTo(b.chapterIndex)
              : b.chapterIndex.compareTo(a.chapterIndex),
        );
        break;
    }

    return filtered;
  }

  /// 添加书签
  Future<bool> addBookmark(Bookmark bookmark) async {
    try {
      await _repository.insertBookmark(bookmark);
      _bookmarks[bookmark.time] = bookmark;
      _notifyBookmarksChanged();

      AppLogger.instance.debug(
        '[BookmarkService] 添加书签成功: ${bookmark.bookName} - ${bookmark.chapterName}',
      );
      return true;
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 添加书签失败: $e');
      return false;
    }
  }

  /// 更新书签
  Future<bool> updateBookmark(Bookmark bookmark) async {
    try {
      if (!_bookmarks.containsKey(bookmark.time)) {
        AppLogger.instance.debug('[BookmarkService] 书签不存在: ${bookmark.time}');
        return false;
      }

      await _repository.updateBookmark(bookmark);
      _bookmarks[bookmark.time] = bookmark;
      _notifyBookmarksChanged();

      AppLogger.instance.debug(
        '[BookmarkService] 更新书签成功: ${bookmark.bookName} - ${bookmark.chapterName}',
      );
      return true;
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 更新书签失败: $e');
      return false;
    }
  }

  Future<Bookmark?> findPageBookmark({
    required String bookUrl,
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required int chapterPos,
  }) => _repository.findBookmark(
    bookUrl: bookUrl,
    bookName: bookName,
    bookAuthor: bookAuthor,
    chapterIndex: chapterIndex,
    chapterPos: chapterPos,
  );

  /// 删除书签
  Future<bool> deleteBookmark(int time) async {
    try {
      final deleted = await _repository.deleteBookmark(time);
      _bookmarks.remove(time);
      _notifyBookmarksChanged();

      AppLogger.instance.debug('[BookmarkService] 删除书签: $time');
      return deleted > 0;
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 删除书签失败: $e');
      return false;
    }
  }

  /// 批量删除书签
  Future<int> deleteBookmarks(List<int> times) async {
    try {
      final deletedCount = await _repository.deleteBookmarks(times);

      for (final time in times) {
        _bookmarks.remove(time);
      }

      if (deletedCount > 0) {
        _notifyBookmarksChanged();
        AppLogger.instance.debug('[BookmarkService] 批量删除书签成功: $deletedCount 个');
      }

      return deletedCount;
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 批量删除书签失败: $e');
      return 0;
    }
  }

  /// 删除指定书籍的所有书签
  Future<int> deleteBookmarksByBook(String bookName, String bookAuthor) async {
    try {
      final deletedCount = await _repository.deleteBookmarksByBook(
        bookName,
        bookAuthor,
      );

      // 从内存中移除
      _bookmarks.removeWhere(
        (key, bookmark) =>
            bookmark.bookName == bookName && bookmark.bookAuthor == bookAuthor,
      );

      if (deletedCount > 0) {
        _notifyBookmarksChanged();
      }

      return deletedCount;
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 删除书籍书签失败: $e');
      return 0;
    }
  }

  /// 根据时间获取书签
  Bookmark? getBookmark(int time) {
    return _bookmarks[time];
  }

  /// 检查书签是否存在
  bool hasBookmark(int time) {
    return _bookmarks.containsKey(time);
  }

  /// 检查指定位置是否已有书签
  bool hasBookmarkAt(
    String bookName,
    String bookAuthor,
    int chapterIndex,
    int chapterPos,
  ) {
    return _bookmarks.values.any(
      (bookmark) =>
          bookmark.bookName == bookName &&
          bookmark.bookAuthor == bookAuthor &&
          bookmark.chapterIndex == chapterIndex &&
          bookmark.chapterPos == chapterPos,
    );
  }

  /// 获取书签统计信息
  Map<String, dynamic> getBookmarkStats() {
    final bookmarks = _bookmarks.values.toList();
    final bookCount = bookmarks.map((b) => b.bookKey).toSet().length;

    return {
      'totalBookmarks': bookmarks.length,
      'totalBooks': bookCount,
      'withContent': bookmarks.where((b) => b.hasContent).length,
      'recentBookmarks': bookmarks
          .where((b) => DateTime.now().difference(b.createdTime).inDays <= 7)
          .length,
    };
  }

  /// 导出书签数据
  String exportBookmarks({List<Bookmark>? bookmarks}) {
    final data = bookmarks ?? _bookmarks.values.toList();
    final exportData = {
      'version': '1.0',
      'exportTime': DateTime.now().millisecondsSinceEpoch,
      'count': data.length,
      'bookmarks': data.map((b) => b.toJson()).toList(),
    };

    return jsonEncode(exportData);
  }

  /// 导入书签数据
  Future<Map<String, dynamic>> importBookmarks(
    String jsonData, {
    bool overwriteExisting = false,
  }) async {
    try {
      final data = jsonDecode(jsonData) as Map<String, dynamic>;
      final bookmarksData = data['bookmarks'] as List<dynamic>;

      int importedCount = 0;
      int skippedCount = 0;
      int failedCount = 0;

      for (final bookmarkData in bookmarksData) {
        try {
          final bookmark = Bookmark.fromJson(
            bookmarkData as Map<String, dynamic>,
          );

          if (_bookmarks.containsKey(bookmark.time) && !overwriteExisting) {
            skippedCount++;
            continue;
          }

          _bookmarks[bookmark.time] = bookmark;
          importedCount++;
        } catch (e) {
          failedCount++;
          AppLogger.instance.error('[BookmarkService] 导入书签失败: $e');
        }
      }

      if (importedCount > 0) {
        await _saveBookmarks();
        _notifyBookmarksChanged();
      }

      return {
        'success': true,
        'imported': importedCount,
        'skipped': skippedCount,
        'failed': failedCount,
        'total': bookmarksData.length,
      };
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 导入书签数据失败: $e');
      return {
        'success': false,
        'error': e.toString(),
        'imported': 0,
        'skipped': 0,
        'failed': 0,
        'total': 0,
      };
    }
  }

  /// 清空所有书签
  Future<void> clearAllBookmarks() async {
    try {
      await _repository.clearAllBookmarks();
      _bookmarks.clear();
      _notifyBookmarksChanged();
      AppLogger.instance.debug('[BookmarkService] 已清空所有书签');
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 清空书签失败: $e');
    }
  }

  /// 加载书签数据
  Future<void> _loadBookmarks() async {
    try {
      // 从数据库加载所有书签
      final bookmarks = await _repository.getAllBookmarks();
      _bookmarks.clear();
      for (final bookmark in bookmarks) {
        _bookmarks[bookmark.time] = bookmark;
      }
      AppLogger.instance.debug(
        '[BookmarkService] 书签数据加载完成: ${_bookmarks.length} 个',
      );
      _notifyBookmarksChanged();
    } catch (e) {
      AppLogger.instance.error('[BookmarkService] 加载书签数据失败: $e');
    }
  }

  /// 保存书签数据（不需要单独实现，由Repository处理）
  Future<void> _saveBookmarks() async {
    // Repository 已经在每个操作中保存到数据库
    // 这个方法保留用于兼容性
    AppLogger.instance.debug('[BookmarkService] 书签数据已保存到数据库');
  }

  /// 通知书签数据变化
  void _notifyBookmarksChanged() {
    final bookmarks = getAllBookmarks();
    _bookmarksController.add(bookmarks);
  }

  /// 释放资源
  void dispose() {
    _bookmarksController.close();
  }
}
