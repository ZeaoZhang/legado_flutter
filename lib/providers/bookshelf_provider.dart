import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/book/book_deletion_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 枚举名沿用已保存的排序键，书架菜单和通用设置展示同一组选项。
enum BookshelfSort {
  name('按书名'),
  author('按作者'),
  lastReadTime('按最近阅读'),
  addTime('按添加时间'),
  updateTime('按更新时间'),
  progress('按阅读进度');

  const BookshelfSort(this.label);
  final String label;
}

/// Enhanced Bookshelf Provider with state persistence and lifecycle management
///
/// Manages bookshelf state including:
/// - Book list for current group
/// - Group selection
/// - Sort preferences
/// - View preferences
/// - File existence checking
/// - Filter missing file books
///
/// State is automatically persisted to SharedPreferences and restored on initialization.
class BookshelfProvider extends ChangeNotifier {
  static const String _tag = 'BookshelfProvider';
  static const String _prefKeyCurrentGroup = 'bookshelf_current_group';
  static const String _prefKeySortType = 'bookshelf_sort_type';
  static const String _prefKeyViewMode = 'bookshelf_view_mode';
  static const String _prefKeyHideMissingFiles = 'bookshelf_hide_missing_files';

  final BookRepository _repository;
  final FileService _fileService = FileService();
  late final BookDeletionService _deletionService;

  /// 初始化锁，防止并发初始化导致的竞态条件
  /// 使用 Lock 替代简单的 bool 标志，确保线程安全
  final Lock _initLock = Lock();
  final _preferencesLock = Lock();

  List<Book> _books = [];
  bool _isLoading = false;
  int _booksLoadRevision = 0;
  String? _error;
  int _currentGroupId = BookGroup.idAll;
  BookshelfSort _sort = BookshelfSort.lastReadTime;
  String _viewMode = 'grid'; // 'grid' or 'list'
  bool _isInitialized = false;

  /// Provider 是否已 disposed，用于支持异步操作的取消
  bool _mounted = true;
  Map<String, bool> _fileExistenceCache = {};
  bool _hideMissingFileBooks = true; // 默认隐藏文件不存在的书籍

  // 多选模式状态
  Set<String> _selectedBooks = {};
  bool _isSelecting = false;

  // Getters
  List<Book> get books {
    if (!_hideMissingFileBooks) {
      return List.unmodifiable(_books);
    }

    // 过滤掉文件不存在的书籍
    final filteredBooks = _books.where((book) {
      // 对于本地书籍，检查文件是否存在
      if (book.origin == 'local') {
        final exists = _fileExistenceCache[book.bookUrl];
        // 如果文件存在性未知，先显示出来（可能还在检查中）
        return exists == null || exists == true;
      }
      // 对于网络书籍，总是显示
      return true;
    }).toList();

    return List.unmodifiable(filteredBooks);
  }

  /// 获取所有书籍（包括文件不存在的）
  List<Book> get allBooks => List.unmodifiable(_books);

  bool get isLoading => _isLoading;
  String? get error => _error;
  int get currentGroupId => _currentGroupId;
  String get sortType => _sort.name;
  String get viewMode => _viewMode;
  bool get isInitialized => _isInitialized;
  int get bookCount => books.length; // 使用过滤后的数量
  int get allBookCount => _books.length; // 总数量
  bool get hasBooks => books.isNotEmpty;
  bool get hasError => _error != null;
  Map<String, bool> get fileExistenceCache =>
      Map.unmodifiable(_fileExistenceCache);
  bool get hideMissingFileBooks => _hideMissingFileBooks;

  // 多选模式 Getters
  Set<String> get selectedBooks => Set.unmodifiable(_selectedBooks);
  bool get isSelecting => _isSelecting;
  int get selectedCount => _selectedBooks.length;

  /// 获取已选中的书籍对象列表
  List<Book> get selectedBookObjects {
    return _books.where((b) => _selectedBooks.contains(b.bookUrl)).toList();
  }

  BookshelfProvider({
    required DatabaseService databaseService,
    BookRepository? repository,
  }) : _repository =
           repository ?? BookRepository(databaseService: databaseService) {
    _chapterCache = ChapterCacheRepository(databaseService: databaseService);
    _deletionService = BookDeletionService(databaseService: databaseService);
  }

  late final ChapterCacheRepository _chapterCache;

  Future<({bool canOpenLatest, ({int current, int end})? offline})>
  getRecentReadingAvailability(Book book, {bool Function()? isCurrent}) async {
    final canOpenLatest = await _chapterCache.hasKnownLatestChapter(book);
    try {
      final preferences = await SharedPreferences.getInstance();
      final config = ReadConfigManager(
        sharedPreferences: preferences,
      ).loadReadConfig();
      final offline = await _chapterCache.getOfflineReadingRange(
        book,
        reversed: config.reverseToc,
        isCurrent: isCurrent,
      );
      return (canOpenLatest: canOpenLatest, offline: offline);
    } on FileSystemException catch (error) {
      AppLogger.instance.debug('读取离线章节状态失败: $error');
      return (canOpenLatest: canOpenLatest, offline: null);
    }
  }

  /// Initialize bookshelf provider
  ///
  /// 使用 Lock 防止并发初始化导致的竞态条件
  /// 初始化流程：加载持久化状态 -> 加载书籍 -> 异步检查文件存在性（不阻塞）
  Future<void> initialize() async {
    // 使用 Lock 确保初始化逻辑的线程安全，防止并发调用
    await _initLock.synchronized(() async {
      // 防止重复初始化
      if (!_mounted || _isInitialized) {
        return;
      }

      final revisionBeforeInitialization = _booksLoadRevision;
      try {
        _setLoading(true);
        AppLogger.instance.debug('[$_tag] Initializing bookshelf provider');

        // Load persisted preferences
        await _loadPersistedState(revisionBeforeInitialization);

        // A refresh or group switch during preference loading already owns
        // the bookshelf. Do not replace its result with an initialization load.
        if (!_mounted) return;
        if (revisionBeforeInitialization == _booksLoadRevision) {
          await loadBooks();
        }
        if (!_mounted) return;

        _isInitialized = true;
        AppLogger.instance.info(
          '[$_tag] Bookshelf provider initialized successfully',
        );

        // 异步检查文件存在性，不阻塞初始化流程
        // 使用 Isolate 批量检查，避免阻塞 UI 线程
        _checkBooksFileExistenceAsync();
      } catch (e, stackTrace) {
        AppLogger.instance.error(
          '[$_tag] Failed to initialize bookshelf provider',
          e,
          stackTrace,
        );
        if (_mounted && revisionBeforeInitialization == _booksLoadRevision) {
          _setError('Failed to initialize: $e');
        }
      } finally {
        if (_mounted && revisionBeforeInitialization == _booksLoadRevision) {
          _setLoading(false);
        }
      }
    });
  }

  /// 异步检查书籍文件存在性（不阻塞初始化）
  ///
  /// 在后台执行文件检查，完成后自动更新 UI
  void _checkBooksFileExistenceAsync() {
    // 使用 Future.microtask 确保不阻塞当前帧
    Future.microtask(() async {
      if (!_mounted) return;
      await checkBooksFileExistencePaginated();
    });
  }

  /// Load persisted state from SharedPreferences
  Future<void> _loadPersistedState(int loadRevision) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_mounted) return;

      // A group selected while startup was pending takes precedence.
      if (loadRevision == _booksLoadRevision) {
        _currentGroupId = prefs.getInt(_prefKeyCurrentGroup) ?? BookGroup.idAll;
      }

      // Load sort preference
      final savedSort = prefs.getString(_prefKeySortType);
      _sort = BookshelfSort.values.firstWhere(
        (sort) => sort.name == savedSort,
        orElse: () => BookshelfSort.lastReadTime,
      );

      // Load view mode
      _viewMode = prefs.getString(_prefKeyViewMode) == 'list' ? 'list' : 'grid';

      // Load hide missing files preference
      _hideMissingFileBooks = prefs.getBool(_prefKeyHideMissingFiles) ?? true;

      AppLogger.instance.debug(
        '[$_tag] Loaded persisted state - Group: $_currentGroupId, Sort: $sortType, View: $_viewMode, HideMissing: $_hideMissingFileBooks',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to load persisted state',
        e,
        stackTrace,
      );
      // Use defaults if loading fails
    }
  }

  // A group switch must not overwrite a pending layout or sort change.
  Future<bool> _persist(Map<String, Object> values) =>
      _preferencesLock.synchronized(() async {
        final prefs = await SharedPreferences.getInstance();
        final saved = await SettingsService(prefs).savePreferences(values);
        return saved == SettingsSaveResult.saved;
      });

  Future<void> reloadAfterReading() async {
    // An empty group cannot have a recent item. Imports refresh it explicitly.
    if (books.isEmpty) return;
    await BookReadingService.waitForProgressWrites();
    if (_mounted) await loadBooks();
  }

  /// Load books for current group
  Future<void> loadBooks() async {
    if (!_mounted) return;
    final revision = ++_booksLoadRevision;
    final groupId = _currentGroupId;
    bool ownsLoad() =>
        _mounted &&
        revision == _booksLoadRevision &&
        groupId == _currentGroupId;
    _error = null;
    _setLoading(true);

    try {
      AppLogger.instance.debug('[$_tag] Loading books for group: $groupId');

      final books = await _loadBooksByGroup(groupId);
      if (!ownsLoad()) return;
      _books = books;

      // Apply current sort
      _applySortToBooks();

      AppLogger.instance.info(
        '[$_tag] Loaded ${_books.length} books successfully',
      );
    } catch (e, stackTrace) {
      if (!ownsLoad()) return;
      AppLogger.instance.error('[$_tag] Failed to load books', e, stackTrace);
      _error = 'Failed to load books: $e';
      _books = []; // Clear books on error
    } finally {
      if (ownsLoad()) _setLoading(false);
    }
  }

  /// 根据分组ID加载书籍
  Future<List<Book>> _loadBooksByGroup(int groupId) async {
    switch (groupId) {
      case BookGroup.idAll:
        // 全部书籍
        return await _repository.getAllBooks();

      case BookGroup.idLocal:
        // 本地书籍
        return await _repository.getBooksWithFilter(origin: 'local');

      case BookGroup.idAudio:
        // 音频书籍
        return await _repository.getBooksWithFilter(type: 1);

      case BookGroup.idNetNone:
        // 未分组的网络书籍
        final books = await _repository.getAllBooks();
        return books.where((b) => b.group == 0 && b.origin != 'local').toList();

      case BookGroup.idLocalNone:
        // 未分组的本地书籍
        return await _repository.getBooksWithFilter(
          groupId: 0,
          origin: 'local',
        );

      default:
        // 自定义分组
        return await _repository.getBooksWithFilter(groupId: groupId);
    }
  }

  /// 检查所有书籍的文件存在性
  ///
  /// @deprecated 请使用 [checkBooksFileExistencePaginated] 或 [checkBooksFileExistenceInIsolate]
  /// 此方法保留用于向后兼容，但性能较差（同步遍历所有书籍）
  @Deprecated(
    '使用 checkBooksFileExistencePaginated 或 checkBooksFileExistenceInIsolate 以获得更好的性能',
  )
  Future<void> checkBooksFileExistence() async {
    if (_books.isEmpty) return;

    try {
      final bookUrls = _books.map((b) => b.bookUrl).toList();
      _fileExistenceCache = await _fileService.checkBooksFileExistence(
        bookUrls,
      );

      final missingCount = _fileExistenceCache.values
          .where((exists) => !exists)
          .length;
      if (missingCount > 0) {
        AppLogger.instance.warning(
          '[$_tag] Found $missingCount books with missing files',
        );
      }

      notifyListeners();
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to check books file existence',
        e,
        stackTrace,
      );
    }
  }

  /// 使用 Isolate 批量检查书籍文件存在性
  ///
  /// 对于大量书籍（>=50本），使用独立 Isolate 执行文件检查
  /// 避免阻塞 UI 线程，提升用户体验
  ///
  /// [urls] 要检查的书籍 URL 列表
  /// 返回 URL -> 是否存在 的映射
  Future<Map<String, bool>> checkBooksFileExistenceInIsolate(
    List<String> urls,
  ) async {
    if (urls.isEmpty) return {};

    // 少量书籍（<50本）直接在主线程检查，避免 Isolate 创建开销
    if (urls.length < 50) {
      AppLogger.instance.debug('[$_tag] 书籍数量较少 (${urls.length})，直接检查');
      return await _fileService.checkBooksFileExistence(urls);
    }

    // 大量书籍使用 compute 在独立 Isolate 中执行
    AppLogger.instance.debug('[$_tag] 使用 Isolate 检查 ${urls.length} 本书籍的文件存在性');
    return await compute(_checkFilesInIsolate, urls);
  }

  /// 在独立 Isolate 中执行文件存在性检查
  ///
  /// 静态方法，用于 compute 函数
  /// 注意：此方法在独立 Isolate 中运行，无法访问实例变量
  static Map<String, bool> _checkFilesInIsolate(List<String> urls) {
    final result = <String, bool>{};
    for (final url in urls) {
      try {
        // 只检查本地文件（以 / 开头或 file:// 协议）
        if (url.startsWith('/')) {
          result[url] = File(url).existsSync();
        } else if (url.startsWith('file://')) {
          final path = Uri.parse(url).toFilePath();
          result[url] = File(path).existsSync();
        } else {
          // 非本地文件（网络书籍）默认存在
          result[url] = true;
        }
      } catch (e) {
        // 检查失败，默认不存在
        result[url] = false;
      }
    }
    return result;
  }

  /// 检查单本书籍的文件存在性（懒加载）
  ///
  /// 适用于打开本地书籍时的即时检查
  /// 仅在打开书籍时检查，而非书架加载时全量检查
  ///
  /// [book] 要检查的书籍
  /// 返回文件是否存在
  Future<bool> checkSingleBookFileExistence(Book book) async {
    // 非本地书籍直接返回 true
    if (book.origin != 'local') return true;

    // 检查缓存，如果已有结果则直接返回
    final cached = _fileExistenceCache[book.bookUrl];
    if (cached != null) return cached;

    // 执行检查并更新缓存
    final exists = await _fileService.checkBookFileExists(book.bookUrl);
    _fileExistenceCache[book.bookUrl] = exists;

    if (!exists) {
      AppLogger.instance.warning(
        '[$_tag] 书籍文件不存在: ${book.name} (${book.bookUrl})',
      );
    }

    return exists;
  }

  /// 分页检查书籍文件存在性
  ///
  /// 每批检查 [pageSize] 本书籍，批次之间让出 UI 线程
  /// 支持通过 [_mounted] 取消操作
  ///
  /// [pageSize] 每批检查的书籍数量，默认 50
  Future<void> checkBooksFileExistencePaginated({int pageSize = 50}) async {
    // 只检查本地书籍
    final localBooks = _books.where((b) => b.origin == 'local').toList();
    if (localBooks.isEmpty) {
      AppLogger.instance.debug('[$_tag] 没有本地书籍需要检查');
      return;
    }

    AppLogger.instance.debug('[$_tag] 开始分页检查 ${localBooks.length} 本本地书籍的文件存在性');

    final stopwatch = Stopwatch()..start();

    for (int i = 0; i < localBooks.length; i += pageSize) {
      // 支持取消操作：如果 Provider 已 disposed，则停止检查
      if (!_mounted) {
        AppLogger.instance.debug('[$_tag] Provider 已 disposed，停止文件检查');
        return;
      }

      // 获取当前批次的书籍 URL
      final batch = localBooks
          .skip(i)
          .take(pageSize)
          .map((b) => b.bookUrl)
          .toList();

      // 使用 Isolate 检查当前批次
      final results = await checkBooksFileExistenceInIsolate(batch);
      _fileExistenceCache.addAll(results);

      // 批次之间让出 UI 线程，避免卡顿
      // 使用 50ms 延迟，保证 UI 流畅（60fps = 16.7ms/帧）
      await Future.delayed(const Duration(milliseconds: 50));
    }

    stopwatch.stop();

    // 统计丢失文件数量
    final missingCount = _fileExistenceCache.values
        .where((exists) => !exists)
        .length;

    AppLogger.instance.info(
      '[$_tag] 文件存在性检查完成，耗时 ${stopwatch.elapsedMilliseconds}ms，'
      '${localBooks.length} 本书籍，$missingCount 本文件丢失',
    );

    // 检查完成后通知 UI 更新
    if (_mounted) {
      notifyListeners();
    }
  }

  /// 检查单个书籍的文件存在性
  Future<bool> checkBookFileExists(String bookUrl) async {
    try {
      final exists = await _fileService.checkBookFileExists(bookUrl);
      _fileExistenceCache[bookUrl] = exists;
      notifyListeners();
      return exists;
    } catch (e) {
      AppLogger.instance.error('[$_tag] Failed to check file existence', e);
      return false;
    }
  }

  /// 获取书籍的文件存在状态
  bool? getBookFileStatus(String bookUrl) {
    return _fileExistenceCache[bookUrl];
  }

  /// 获取所有文件丢失的书籍
  List<Book> getMissingFileBooks() {
    return _books.where((book) {
      final exists = _fileExistenceCache[book.bookUrl];
      return exists != null && !exists;
    }).toList();
  }

  /// Switch to a different book group
  Future<void> switchGroup(int groupId) async {
    if (!_mounted || _currentGroupId == groupId) return;

    _currentGroupId = groupId;

    AppLogger.instance.debug('[$_tag] Switching to group: $groupId');

    // Claim the load before persistence yields to another group switch.
    final revision = _booksLoadRevision + 1;
    await Future.wait<void>([
      _persist({_prefKeyCurrentGroup: groupId}).then<void>((_) {}),
      loadBooks(),
    ]);

    if (revision == _booksLoadRevision) _checkBooksFileExistenceAsync();
  }

  /// Set view mode (grid or list)
  Future<bool> setViewMode(String mode) async {
    if (mode != 'grid' && mode != 'list') return false;
    if (!await _persist({_prefKeyViewMode: mode})) return false;
    _viewMode = mode;
    if (_mounted) notifyListeners();
    return true;
  }

  /// 切换是否隐藏文件不存在的书籍
  Future<void> toggleHideMissingFileBooks() async {
    _hideMissingFileBooks = !_hideMissingFileBooks;
    await _persist({_prefKeyHideMissingFiles: _hideMissingFileBooks});
    notifyListeners();

    final hiddenCount = getMissingFileBooks().length;
    AppLogger.instance.debug(
      '[$_tag] Hide missing file books: $_hideMissingFileBooks ($hiddenCount books affected)',
    );
  }

  /// 设置是否隐藏文件不存在的书籍
  Future<void> setHideMissingFileBooks(bool hide) async {
    if (_hideMissingFileBooks == hide) return;

    _hideMissingFileBooks = hide;
    await _persist({_prefKeyHideMissingFiles: _hideMissingFileBooks});
    notifyListeners();

    AppLogger.instance.debug('[$_tag] Hide missing file books set to: $hide');
  }

  /// 添加书籍到书架
  Future<void> addBook(Book book) async {
    try {
      await _repository.insertOrUpdateBook(book);

      // 如果当前分组匹配，则添加到列表
      if (_shouldBookShowInCurrentGroup(book)) {
        _books.add(book);

        // 检查新书的文件存在性
        await checkBookFileExists(book.bookUrl);
      }

      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('添加书籍失败: $e');
      notifyListeners();
    }
  }

  /// 判断书籍是否应该在当前分组中显示
  bool _shouldBookShowInCurrentGroup(Book book) {
    switch (_currentGroupId) {
      case BookGroup.idAll:
        return true;
      case BookGroup.idLocal:
        return book.origin == 'local';
      case BookGroup.idAudio:
        return BookType.isAudio(book.type);
      case BookGroup.idNetNone:
        return book.group == 0 && book.origin != 'local';
      case BookGroup.idLocalNone:
        return book.group == 0 && book.origin == 'local';
      default:
        return book.group == _currentGroupId;
    }
  }

  /// 从书架删除书籍
  ///
  /// [bookUrl] 书籍URL
  /// [deleteOriginalFile] 是否删除原始文件（仅对本地书籍有效）
  Future<bool> removeBook(
    String bookUrl, {
    bool deleteOriginalFile = false,
  }) async {
    try {
      _setLoading(true);
      _error = null;

      // 找到要删除的书籍
      final book = _books.firstWhere(
        (b) => b.bookUrl == bookUrl,
        orElse: () => throw Exception('书籍不存在'),
      );

      // 使用删除服务彻底删除
      final success = await _deletionService.deleteBook(
        book,
        deleteOriginalFile: deleteOriginalFile,
      );

      if (success) {
        _books.removeWhere((book) => book.bookUrl == bookUrl);
        _fileExistenceCache.remove(bookUrl);
        _selectedBooks.remove(bookUrl);
        AppLogger.instance.info('[$_tag] 成功删除书籍: ${book.name}');
      } else {
        throw Exception('删除书籍失败');
      }

      _setLoading(false);
      return success;
    } catch (e) {
      _setLoading(false);
      AppLogger.instance.error('[$_tag] 删除书籍失败', e);
      return false;
    }
  }

  /// 批量删除书籍
  ///
  /// [bookUrls] 书籍URL列表
  /// [deleteOriginalFile] 是否删除原始文件（仅对本地书籍有效）
  ///
  /// 返回删除结果：{successCount, failureCount, failedBooks}
  Future<Map<String, dynamic>> removeBooks(
    List<String> bookUrls, {
    bool deleteOriginalFile = false,
  }) async {
    try {
      _setLoading(true);
      _error = null;

      // 找到要删除的书籍对象
      final booksToDelete = _books
          .where((book) => bookUrls.contains(book.bookUrl))
          .toList();

      // 使用删除服务批量删除
      final result = await _deletionService.deleteBooks(
        booksToDelete,
        deleteOriginalFile: deleteOriginalFile,
      );

      // 同名书籍也要按 URL 区分，失败项保留在书架上，方便重试。
      final removed = booksToDelete.map((book) => book.bookUrl).toSet()
        ..removeAll(result['failedBookUrls'] as List<String>);
      _books.removeWhere((book) => removed.contains(book.bookUrl));
      _selectedBooks.removeAll(removed);
      for (final url in removed) {
        _fileExistenceCache.remove(url);
      }

      AppLogger.instance.info(
        '[$_tag] 批量删除完成: 成功 ${result['successCount']}, 失败 ${result['failureCount']}',
      );

      _setLoading(false);
      return result;
    } catch (e) {
      _setLoading(false);
      AppLogger.instance.error('[$_tag] 批量删除书籍失败', e);
      return {
        'successCount': 0,
        'failureCount': bookUrls.length,
        'failedBooks': bookUrls,
      };
    }
  }

  /// 清除书籍缓存
  ///
  /// [bookUrl] 书籍URL
  Future<void> clearBookCache(String bookUrl) async {
    try {
      final book = _books.firstWhere(
        (b) => b.bookUrl == bookUrl,
        orElse: () => throw Exception('书籍不存在'),
      );

      await _deletionService.clearBookCache(book);
      AppLogger.instance.info('[$_tag] 成功清除书籍缓存: ${book.name}');
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.error('[$_tag] 清除书籍缓存失败', e);
      rethrow;
    }
  }

  /// 批量清除缓存
  ///
  /// [bookUrls] 书籍URL列表
  Future<void> clearBooksCache(List<String> bookUrls) async {
    try {
      _setLoading(true);

      final books = _books
          .where((book) => bookUrls.contains(book.bookUrl))
          .toList();
      await _deletionService.clearBooksCache(books);

      AppLogger.instance.info('[$_tag] 成功清除 ${books.length} 本书籍的缓存');
      _setLoading(false);
    } catch (e) {
      _error = e.toString();
      _setLoading(false);
      AppLogger.instance.error('[$_tag] 批量清除缓存失败', e);
      rethrow;
    }
  }

  /// 更新书籍信息
  Future<void> updateBook(Book book) async {
    try {
      await _repository.updateBook(book);
      final index = _books.indexWhere((b) => b.bookUrl == book.bookUrl);

      // 如果书籍在当前列表中
      if (index != -1) {
        // 检查更新后是否还应该显示在当前分组
        if (_shouldBookShowInCurrentGroup(book)) {
          _books[index] = book;
        } else {
          _books.removeAt(index);
          _fileExistenceCache.remove(book.bookUrl);
        }
      } else {
        // 如果书籍不在当前列表但应该显示
        if (_shouldBookShowInCurrentGroup(book)) {
          _books.add(book);
          await checkBookFileExists(book.bookUrl);
        }
      }

      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('更新书籍失败: $e');
      notifyListeners();
    }
  }

  /// 批量更新书籍分组
  Future<void> updateBooksGroup(List<String> bookUrls, int groupId) async {
    try {
      final changed = await _repository.batchUpdateGroup(bookUrls, groupId);
      if (!_mounted) return;
      await refresh();
      if (changed != bookUrls.length) throw StateError('书架书籍已变更');
    } catch (e) {
      // 操作失败时保留书架及选中项，让用户可以直接重试。
      AppLogger.instance.debug('批量更新分组失败: $e');
      rethrow;
    }
  }

  /// 更新书籍阅读进度
  Future<void> updateReadProgress(
    String bookUrl,
    int chapterIndex,
    int chapterPos,
  ) async {
    try {
      await _repository.updateBookProgress(
        bookUrl: bookUrl,
        chapterIndex: chapterIndex,
        chapterPos: chapterPos,
      );

      // 更新本地列表中的书籍
      final index = _books.indexWhere((b) => b.bookUrl == bookUrl);
      if (index != -1) {
        _books[index] = _books[index].copyWith(
          durChapterIndex: chapterIndex,
          durChapterPos: chapterPos,
          durChapterTime: DateTime.now().millisecondsSinceEpoch,
        );
        notifyListeners();
      }
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('更新阅读进度失败: $e');
      notifyListeners();
    }
  }

  /// 按分组筛选书籍
  List<Book> getBooksByGroup(int group) {
    return _books.where((book) => book.group == group).toList();
  }

  /// 搜索书籍
  List<Book> searchBooks(String query) {
    if (query.isEmpty) return _books;

    return _books.where((book) {
      return book.name.toLowerCase().contains(query.toLowerCase()) ||
          book.author.toLowerCase().contains(query.toLowerCase());
    }).toList();
  }

  /// 获取最近阅读的书籍
  List<Book> getRecentBooks() {
    final recentBooks = _books
        .where((book) => book.durChapterTime > 0)
        .toList();
    recentBooks.sort((a, b) => b.durChapterTime.compareTo(a.durChapterTime));
    return recentBooks.take(10).toList();
  }

  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// Sort books by specified type
  Future<bool> sortBooks(String sortType) async {
    final next = BookshelfSort.values
        .where((sort) => sort.name == sortType)
        .firstOrNull;
    if (next == null || !await _persist({_prefKeySortType: next.name})) {
      return false;
    }
    _sort = next;
    _applySortToBooks();
    if (_mounted) notifyListeners();
    return true;
  }

  /// Apply current sort to books list
  void _applySortToBooks() {
    switch (_sort) {
      case BookshelfSort.name:
        _books.sort((a, b) => a.name.compareTo(b.name));
        break;
      case BookshelfSort.author:
        _books.sort((a, b) => (a.author).compareTo(b.author));
        break;
      case BookshelfSort.lastReadTime:
        _books.sort((a, b) => b.durChapterTime.compareTo(a.durChapterTime));
        break;
      case BookshelfSort.addTime:
        _books.sort((a, b) => b.lastCheckTime.compareTo(a.lastCheckTime));
        break;
      case BookshelfSort.updateTime:
        _books.sort(
          (a, b) => b.latestChapterTime.compareTo(a.latestChapterTime),
        );
        break;
      case BookshelfSort.progress:
        _books.sort((a, b) {
          final progressA =
              a.durChapterIndex.toDouble() /
              (a.totalChapterNum > 0 ? a.totalChapterNum : 1);
          final progressB =
              b.durChapterIndex.toDouble() /
              (b.totalChapterNum > 0 ? b.totalChapterNum : 1);
          return progressB.compareTo(progressA);
        });
        break;
    }
  }

  /// Refresh bookshelf data
  Future<void> refresh() async {
    AppLogger.instance.debug('[$_tag] Refreshing bookshelf');
    await loadBooks();
    // 刷新时使用分页检查，不阻塞 UI
    _checkBooksFileExistenceAsync();
  }

  // Private helper methods
  void _setError(String error) {
    _error = error;
    notifyListeners();
  }

  // ==================== 多选模式方法 ====================

  /// 切换多选模式
  void toggleSelectionMode() {
    _isSelecting = !_isSelecting;
    if (!_isSelecting) {
      _selectedBooks.clear();
    }
    notifyListeners();
  }

  /// 进入多选模式（通常由长按触发）
  void enterSelectionMode() {
    if (!_isSelecting) {
      _isSelecting = true;
      notifyListeners();
    }
  }

  /// 退出多选模式
  void exitSelectionMode() {
    _isSelecting = false;
    _selectedBooks.clear();
    notifyListeners();
  }

  /// 切换单本书籍的选中状态
  void toggleBookSelection(String bookUrl) {
    if (_selectedBooks.contains(bookUrl)) {
      _selectedBooks.remove(bookUrl);
    } else {
      _selectedBooks.add(bookUrl);
    }
    notifyListeners();
  }

  /// 选中单本书籍
  void selectBook(String bookUrl) {
    _selectedBooks.add(bookUrl);
    notifyListeners();
  }

  /// 取消选中单本书籍
  void deselectBook(String bookUrl) {
    _selectedBooks.remove(bookUrl);
    notifyListeners();
  }

  /// 全选当前显示的书籍
  void selectAllBooks() {
    _selectedBooks.addAll(books.map((b) => b.bookUrl));
    notifyListeners();
  }

  /// 取消全选
  void deselectAllBooks() {
    _selectedBooks.clear();
    notifyListeners();
  }

  /// 反选
  void invertSelection() {
    final allUrls = books.map((b) => b.bookUrl).toSet();
    final newSelection = allUrls.difference(_selectedBooks);
    _selectedBooks = newSelection;
    notifyListeners();
  }

  /// 检查书籍是否被选中
  bool isBookSelected(String bookUrl) {
    return _selectedBooks.contains(bookUrl);
  }

  /// 删除选中的书籍
  ///
  /// [deleteOriginalFile] 是否删除原始文件（仅对本地书籍有效）
  /// 返回删除结果
  Future<Map<String, dynamic>> removeSelectedBooks({
    bool deleteOriginalFile = false,
  }) async {
    if (_selectedBooks.isEmpty) {
      return {'successCount': 0, 'failureCount': 0, 'failedBooks': []};
    }

    final result = await removeBooks(
      _selectedBooks.toList(),
      deleteOriginalFile: deleteOriginalFile,
    );

    if (_mounted && _selectedBooks.isEmpty) exitSelectionMode();
    return result;
  }

  /// 将选中的书籍移动到指定分组
  Future<void> moveSelectedBooksToGroup(int groupId) async {
    if (_selectedBooks.isEmpty) return;

    await updateBooksGroup(_selectedBooks.toList(), groupId);

    // 清空选中状态并退出多选模式
    _selectedBooks.clear();
    _isSelecting = false;
    notifyListeners();
  }

  @override
  void dispose() {
    // 标记为已 disposed，用于取消异步操作
    _mounted = false;
    AppLogger.instance.debug('[$_tag] Disposing bookshelf provider');
    super.dispose();
  }
}
