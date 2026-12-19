///
/// 提供统一的接口处理TXT和EPUB格式的阅读功能
/// 参考Android Legado的ReadBook类
library;

import 'dart:collection';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:legado_ios/models/epub_config.dart';
import 'package:legado_ios/services/file/txt_parser.dart' hide ChapterMatch;
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/epub/epub_parser_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/reading/replace_service.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/cache/preload_service.dart'; // Import PreloadService
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';
import 'package:legado_ios/utils/chapter_text_formatter.dart';
import 'package:legado_ios/utils/logger.dart';

/// 元数据修复状态回调
/// 参数: isFixing - 是否正在修复, message - 状态消息
typedef MetadataFixingCallback = void Function(bool isFixing, String? message);

sealed class ReadingAvailabilityFailure implements Exception {
  const ReadingAvailabilityFailure();
}

final class ChapterBodyUnavailable extends ReadingAvailabilityFailure {
  const ChapterBodyUnavailable();

  @override
  String toString() => '本章正文不可用';
}

final class ReaderConnectionFailure extends ReadingAvailabilityFailure {
  const ReaderConnectionFailure();
}

final class LocalBookUnavailable extends ReadingAvailabilityFailure {
  const LocalBookUnavailable();

  @override
  String toString() => '找不到本地书籍文件';
}

/// 书籍阅读服务
///
/// 提供统一的接口处理TXT和EPUB格式的阅读功能
/// 参考Android Legado的ReadBook类
class BookReadingService {
  final TxtParser _txtParser;
  final PdfParser _pdfParser = PdfParser();
  late final EpubParserService _epubParser; // Make it late final
  final ChapterCacheService _cacheService;
  final FileService _fileService = FileService();
  final Future<File> Function(String bookUrl)? _resolveBookFile;
  final PreloadService? _preloadService;
  final ChapterRepository _chapterRepository;
  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;
  final BookRepository _bookRepository;
  final EffectiveReplaceService _effectiveReplaceService;
  // A reader route can reopen the same book before the old route's save ends.
  static final _progressWrites = <String, Future<void>>{};

  /// Drain the progress writes already queued by departing reader routes.
  static Future<void> waitForProgressWrites() async {
    await Future.wait(_progressWrites.values);
  }

  static final _navigationRevisions = <String, int>{};
  int _navigationRevision = 0;
  int _navigationIntentRevision = 0;
  final _preloads = <Future<void>>{};

  /// A retry continues this reader's last intent; it must not supersede a
  /// newer navigation from another reader for the same book.
  int get navigationRevisionForRetry => _navigationIntentRevision;

  Future<void> finishPreloading() async {
    await Future.wait(_preloads);
  }

  // Use singleton instance for ReplaceService
  ReplaceService get _replaceService => ReplaceService();

  /// 元数据修复状态回调
  MetadataFixingCallback? onMetadataFixingChanged;

  BookReadingService({
    PreloadService? preloadService,
    BookSourceRepository? bookSourceRepository,
    BookSourceService? bookSourceService,
    BookRepository? bookRepository,
    ChapterCacheService? chapterCacheService,
    EffectiveReplaceService? effectiveReplaceService,
    bool openLatest = false,
    TxtParser? txtParser,
    Future<File> Function(String bookUrl)? resolveBookFile,
  }) // Constructor injection
  : _openLatest = openLatest,
       _txtParser = txtParser ?? TxtParser(),
       _resolveBookFile = resolveBookFile,
       _effectiveReplaceService =
           effectiveReplaceService ?? EffectiveReplaceService.instance,
       _preloadService = preloadService,
       _cacheService = chapterCacheService ?? ChapterCacheService(),
       _chapterRepository = ChapterRepository(
         databaseService: DatabaseService(),
       ),
       _bookSourceRepository =
           bookSourceRepository ??
           BookSourceRepository(databaseService: DatabaseService()),
       _bookSourceService =
           bookSourceService ??
           BookSourceService(
             bookSourceRepository ??
                 BookSourceRepository(databaseService: DatabaseService()),
           ),
       _bookRepository =
           bookRepository ??
           BookRepository(databaseService: DatabaseService()) {
    _epubParser = EpubParserService(
      preloadService: _preloadService,
    ); // Instantiate here
  }

  /// 当前打开的书籍
  Book? _currentBook;
  bool _openLatest;

  /// 当前章节列表
  List<BookChapter> _chapters = [];

  /// 当前章节索引
  int _currentChapterIndex = 0;
  int _chapterLoadGeneration = 0;
  int _tocLoadRevision = 0;

  /// 当前章节内容
  String? _currentChapterContent;
  bool _currentChapterUsesTitleFallback = false;
  ReadingAvailabilityFailure? _availabilityFailure;
  ReadingAvailabilityFailure? get availabilityFailure => _availabilityFailure;
  bool get currentChapterHasBody =>
      _currentChapterContent != null && !_currentChapterUsesTitleFallback;
  bool get isLocalBook => _currentBook != null && _isLocalBook(_currentBook!);
  final Set<(int, String)> _readableChapters = {};

  bool hasLoadedChapterBody(BookChapter chapter) =>
      _readableChapters.contains((chapter.index, chapter.url));

  /// 阅读配置
  ReadConfig _readConfig = ReadConfig.defaultConfig;

  /// EPUB配置
  EpubConfig _epubConfig = EpubConfig();

  // Getters
  Book? get currentBook => _currentBook;
  List<BookChapter> get chapters => UnmodifiableListView(_chapters);
  int get currentChapterIndex => _currentChapterIndex;
  BookChapter? get currentChapter =>
      _chapters.isNotEmpty && _currentChapterIndex < _chapters.length
      ? _chapters[_currentChapterIndex]
      : null;
  String? get currentChapterContent => _currentChapterContent;
  ReadConfig get readConfig => _readConfig;
  EpubConfig get epubConfig => _epubConfig;

  /// 打开书籍
  Future<void> openBook(
    Book book, {
    ReadConfig? config,
    bool sourceChanged = false,
  }) async {
    _chapterLoadGeneration++;
    _tocLoadRevision++;
    _availabilityFailure = null;
    _currentChapterContent = null;
    _currentChapterUsesTitleFallback = false;
    _chapters = [];
    _readableChapters.clear();
    try {
      // 1. 强制从数据库重新加载最新的书籍信息，确保进度是最新的
      // UI传递过来的 book 对象可能是旧的（缓存的）
      // Any navigation after this snapshot supersedes its lifecycle saves.
      _navigationRevision = _navigationRevisions[book.bookUrl] ?? 0;
      if (sourceChanged) {
        // A same-URL replacement is a different source snapshot. Older
        // reader instances must not persist their offsets to the new row.
        _navigationRevisions[book.bookUrl] = ++_navigationRevision;
      }
      _navigationIntentRevision = _navigationRevision;
      await _progressWrites[book.bookUrl];
      final freshBook = await _bookRepository.getBookByUrl(book.bookUrl);
      _currentBook = freshBook ?? book;

      _readConfig = config ?? _currentBook!.readConfig ?? _readConfig;

      // 加载章节列表
      await loadChapters();

      // 恢复阅读进度 - 使用数据库中保存的最新进度
      final saved = _currentBook!;
      if (_chapters.isEmpty) throw StateError('目录为空');
      if (_openLatest && !sourceChanged) {
        final index = _readConfig.reverseToc
            ? _chapters.indexWhere((c) => !c.isVolume)
            : _chapters.lastIndexWhere((c) => !c.isVolume);
        if (index < 0) throw StateError('暂无可读章节');
        _openLatest = false;
        await _loadChapter(index, cancelToken: CancelToken());
        // Do not write the target before the body is available. The reader
        // saves this position only after successful pagination/navigation.
        _currentBook = saved.copyWith(
          durChapterIndex: index,
          durChapterTitle: currentChapter?.title,
          durChapterPos: 0,
        );
        return;
      }
      _currentChapterIndex = saved.durChapterIndex
          .clamp(0, _chapters.length - 1)
          .toInt();
      if (saved.durChapterTitle != null &&
          currentChapter?.title != saved.durChapterTitle) {
        final match = matchChapter(
          saved.durChapterTitle,
          _chapters,
          reversed: _readConfig.reverseToc,
          oldIndex: saved.durChapterIndex,
        );
        _currentChapterIndex = match.index;
        _currentBook = saved.copyWith(
          durChapterIndex: match.index,
          durChapterTitle: currentChapter?.title,
          durChapterPos: match.reason == ChapterMatch.title
              ? saved.durChapterPos
              : 0,
        );
      }

      // 预加载当前章节
      await loadChapter(_currentChapterIndex);

      AppLogger.instance.debug(
        '书籍已打开: ${_currentBook!.name}, 当前章节: $_currentChapterIndex, 进度: ${_currentBook!.durChapterPos}',
      );
    } catch (e) {
      if (ChapterCacheService.isConnectionFailure(e)) {
        _availabilityFailure = const ReaderConnectionFailure();
      }
      AppLogger.instance.error('打开书籍失败: $e');
      rethrow;
    }
  }

  void _throwIfCancelled(CancelToken? cancelToken) {
    if (cancelToken?.isCancelled == true) {
      throw cancelToken!.cancelError ?? StateError('Chapter request cancelled');
    }
  }

  /// Loads a source-order snapshot, publishing only after a complete fetch.
  Future<void> loadChapters({
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) async {
    final book = _currentBook;
    if (book == null) throw StateError('未打开任何书籍');
    final revision = ++_tocLoadRevision;
    final reversed = _readConfig.reverseToc;
    final local = _isLocalBook(book);
    void checkActive() {
      _throwIfCancelled(cancelToken);
      if (_tocLoadRevision != revision) throw StateError('目录加载已过期');
    }

    checkActive();
    var sourceBook = book;
    bool replace = false;
    List<BookChapter> sourceOrder;
    if (local) {
      final file = await _getBookFile(book.bookUrl);
      if (!await file.exists()) {
        checkActive();
        const failure = LocalBookUnavailable();
        _availabilityFailure = failure;
        throw failure;
      }
      sourceOrder = _isEpubBook(book)
          ? await _epubParser.parseChapters(file)
          : _isPdfBook(book)
          ? await _pdfParser.parseChapters(file)
          : await _txtParser.parseChapters(file, tocRule: book.tocRule);
    } else {
      sourceOrder = forceRefresh
          ? const []
          : await _chapterRepository.getChaptersByBookUrl(book.bookUrl);
      replace =
          sourceOrder.isEmpty ||
          sourceOrder.first.url.contains('=&') ||
          sourceOrder.first.url.endsWith('=') ||
          await _shouldRefreshSuspiciousMangaChapters(sourceOrder);
      if (replace) {
        checkActive();
        if (!BookMetadataSanitizer.isBookMetadataValid(book)) {
          sourceBook =
              await _validateOrRefreshMetadata(book) ??
              (throw StateError('元数据修复失败：无法获取有效的目录链接'));
        }
        final source = await _bookSourceRepository.getBookSourceByUrl(
          book.origin,
        );
        if (source == null) throw StateError('未找到对应的书源: ${book.origin}');
        sourceOrder = await _bookSourceService.getChapterList(
          source,
          sourceBook,
          timeout: const Duration(seconds: 60),
          cancelToken: cancelToken,
        );
        checkActive();
        if (sourceOrder.isEmpty) throw StateError('书源返回的章节列表为空');
      }
    }

    final checked = <BookChapter>[];
    for (var index = 0; index < sourceOrder.length; index++) {
      checkActive();
      final chapter = sourceOrder[index];
      // An online cache hit requires parsing the entire response. Treat TOC
      // flags as unverified until reading, recovery or a visible row needs it.
      final isCached =
          local && await _cacheService.isCached(book.bookUrl, chapter.index);
      checked.add(
        chapter.copyWith(
          bookUrl: book.bookUrl,
          index: index,
          isCached: isCached,
        ),
      );
    }
    checkActive();
    if (replace) {
      await flushProgress();
      checkActive();
      final activeChapter = forceRefresh ? currentChapter : null;
      final updatedBook = await _chapterRepository.replaceToc(
        sourceBook,
        checked,
        latestChapterTitle: !identical(sourceBook, book) || !forceRefresh
            ? sourceBook.latestChapterTitle
            : null,
        cancelToken: cancelToken,
        reversed: reversed,
        activeChapter: activeChapter,
        checkActive: checkActive,
      );
      // Cancellation before commit rolls back. Once committed, publish the
      // same snapshot unless the reading service has moved to another book.
      if (_tocLoadRevision != revision) return;
      _chapterLoadGeneration++;
      _currentBook = updatedBook;
      _currentChapterIndex = updatedBook.durChapterIndex;
    }
    _chapters = reversed ? _reverseChapters(checked) : checked;
  }

  static List<BookChapter> _reverseChapters(List<BookChapter> chapters) {
    return List.generate(
      chapters.length,
      (index) => chapters[chapters.length - 1 - index].copyWith(index: index),
    );
  }

  /// 1. 远程漫画源（bookSourceType == 2）
  /// 2. 书源存在 chapterUrl 规则（理论上应能解析出独立章节链接）
  /// 3. 本地章节列表出现“单章且URL等于书籍入口”或“多章但URL全相同且等于入口”
  Future<bool> _shouldRefreshSuspiciousMangaChapters(
    List<BookChapter> chapters,
  ) async {
    if (_currentBook == null || _isLocalBook(_currentBook!)) {
      return false;
    }
    if (chapters.isEmpty) {
      return false;
    }

    final source = await _bookSourceRepository.getBookSourceByUrl(
      _currentBook!.origin,
    );
    if (source == null || source.bookSourceType != 2) {
      return false;
    }

    final chapterUrlRule = source.ruleToc?.chapterUrl?.trim() ?? '';
    if (chapterUrlRule.isEmpty) {
      // 无 chapterUrl 规则时，单章可能是书源预期行为，不做自动刷新。
      return false;
    }

    final chapterListRule = source.ruleToc?.chapterList?.trim() ?? '';
    final looksMultiChapterRule =
        chapterListRule.contains('*') ||
        chapterListRule.contains('[*]') ||
        chapterListRule.contains('@css:') ||
        chapterListRule.contains('@xpath:') ||
        chapterListRule.contains(r'$.') ||
        chapterListRule.contains('//');
    if (!looksMultiChapterRule) {
      return false;
    }

    final normalizedBookUrl = _currentBook!.bookUrl.trim();
    final normalizedTocUrl = _currentBook!.tocUrl.trim();
    final urls = chapters
        .map((e) => e.url.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (urls.isEmpty) {
      return true;
    }

    bool isEntryUrl(String url) {
      return url == normalizedBookUrl ||
          (normalizedTocUrl.isNotEmpty && url == normalizedTocUrl);
    }

    if (chapters.length == 1) {
      final chapterUrl = urls.first;
      return isEntryUrl(chapterUrl);
    }

    final uniqueUrls = urls.toSet();
    if (uniqueUrls.length == 1) {
      return isEntryUrl(uniqueUrls.first);
    }

    return false;
  }

  /// 加载指定章节内容
  ///
  /// [chapterIndex] 章节索引
  /// [forceRefresh] 是否强制刷新（绕过缓存，重新从网络获取）
  Future<String> loadChapter(
    int chapterIndex, {
    bool forceRefresh = false,
    CancelToken? cancelToken,
  }) => _loadChapter(
    chapterIndex,
    forceRefresh: forceRefresh,
    cancelToken: cancelToken,
  );

  Future<String> _loadChapter(
    int chapterIndex, {
    bool forceRefresh = false,
    bool onlineRefetch = false,
    bool cacheOnly = false,
    CancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    if (_currentBook == null || _chapters.isEmpty) {
      throw Exception('未打开任何书籍或章节列表为空');
    }

    if (chapterIndex < 0 || chapterIndex >= _chapters.length) {
      throw Exception('章节索引超出范围: $chapterIndex');
    }

    final bookAtStart = _currentBook!;
    final bookUrlAtStart = bookAtStart.bookUrl;
    final chapter = _chapters[chapterIndex];
    final nextChapterUrl = chapterIndex + 1 < _chapters.length
        ? _chapters[chapterIndex + 1].url
        : null;
    final loadGeneration = ++_chapterLoadGeneration;
    bool ownsLoad() =>
        _currentBook?.bookUrl == bookUrlAtStart &&
        _currentBook?.origin == bookAtStart.origin &&
        _currentChapterIndex == chapterIndex &&
        _chapterLoadGeneration == loadGeneration &&
        chapterIndex < _chapters.length &&
        _chapters[chapterIndex].url == chapter.url;
    final config = _readConfig;
    final epubConfig = _epubConfig;
    _availabilityFailure = null;
    if (_currentChapterIndex != chapterIndex) {
      _currentChapterContent = null;
      _currentChapterUsesTitleFallback = false;
    }
    try {
      _currentChapterIndex = chapterIndex;

      final isLocal = _isLocalBook(bookAtStart);
      // 本地缓存按索引，在线缓存按来源和章节身份写入。
      if (forceRefresh && isLocal) {
        AppLogger.instance.debug('🔄 强制刷新章节: ${chapter.title}');
        await _cacheService.clearChapterCache(bookUrlAtStart, chapterIndex);
      }

      // 尝试从缓存获取内容 (使用正确的API)
      String? content = forceRefresh || onlineRefetch
          ? null
          : isLocal
          ? await _cacheService.getCachedChapterContent(
              bookUrlAtStart,
              chapterIndex,
            )
          : await _cacheService.getCachedOnlineChapter(bookAtStart, chapter);

      // Online files are validated by source and chapter, never deleted by
      // reader index (which can refer to a different chapter in reverse TOC).
      if (isLocal && content != null) {
        // 检测格式损坏：<img src="[" 表示数组被直接拼接而非正确转换
        if (content.contains('<img src="[') ||
            content.contains("<img src='[")) {
          AppLogger.instance.debug('⚠️ 检测到缓存内容损坏（数组未正确转换），将强制重新获取');
          // 清除损坏的缓存
          await _cacheService.clearChapterCache(bookUrlAtStart, chapterIndex);
          content = null;
        }
      }

      // 如果缓存不存在或损坏，从文件/网络读取
      if (content == null || content.trim().isEmpty) {
        if (cacheOnly) throw const ReaderConnectionFailure();
        if (isLocal) {
          final file = await _getBookFile(bookUrlAtStart);
          if (!await file.exists()) throw const LocalBookUnavailable();
          content = await _readLocalBody(
            file,
            bookAtStart,
            chapter,
            epubConfig,
          );

          // 缓存章节内容 - 直接写入文件
          if (content.trim().isNotEmpty) {
            try {
              final filePath = await _cacheService.getChapterCacheFilePath(
                bookUrlAtStart,
                chapterIndex,
              );
              final cacheFile = File(filePath);
              await cacheFile.writeAsString(content);
            } catch (e) {
              AppLogger.instance.error('缓存章节失败: $e');
            }
          }
        } else {
          final cached = await _cacheService.cacheChapter(
            bookAtStart,
            chapter,
            forceRefresh: forceRefresh || onlineRefetch,
            reportConnectionFailure: true,
            nextChapterUrl: nextChapterUrl,
            propagateAuthException: true,
            cancelToken: cancelToken,
          );
          _throwIfCancelled(cancelToken);
          if (cached) {
            content = await _cacheService.getCachedOnlineChapter(
              bookAtStart,
              chapter,
            );
          }
        }
      }

      _throwIfCancelled(cancelToken);
      final titleFallback = '　　${chapter.title}';
      final missingBody = content == null || content.trim().isEmpty;
      if (missingBody && !chapter.isVolume) {
        throw const ChapterBodyUnavailable();
      }
      final usedTitleFallback =
          chapter.isVolume && (missingBody || content == titleFallback);
      final normalizedContent = usedTitleFallback
          ? titleFallback
          : await prepareBody(bookAtStart, content!, config);

      _throwIfCancelled(cancelToken);
      if (!ownsLoad()) return normalizedContent;
      _currentChapterContent = normalizedContent;
      _currentChapterUsesTitleFallback = usedTitleFallback;
      if (!usedTitleFallback) {
        _readableChapters.add((chapter.index, chapter.url));
      }

      // Update the cached status in the main list
      if (!usedTitleFallback && _chapters[chapterIndex].isCached == false) {
        _chapters[chapterIndex] = _chapters[chapterIndex].copyWith(
          isCached: true,
        );
      }

      // Do not launch uncancellable preloads from a request-scoped refresh.
      if (cancelToken == null && !onlineRefetch && !cacheOnly) {
        final preload = _preloadAdjacentChapters(chapterIndex).catchError((
          Object error,
        ) {
          AppLogger.instance.warning('预加载未完成：$error');
        });
        _preloads.add(preload);
        preload.whenComplete(() => _preloads.remove(preload));
      }

      AppLogger.instance.debug('章节已加载: ${chapter.title}');
      return normalizedContent;
    } catch (e) {
      if (ownsLoad() && cancelToken?.isCancelled != true) {
        _currentChapterContent = null;
        _currentChapterUsesTitleFallback = false;
        if (_chapters[chapterIndex].isCached &&
            (cacheOnly ||
                (!forceRefresh &&
                    !onlineRefetch &&
                    e is ChapterBodyUnavailable))) {
          _chapters[chapterIndex] = chapter.copyWith(isCached: false);
        }
        _readableChapters.remove((chapter.index, chapter.url));
        if (e is ReadingAvailabilityFailure) _availabilityFailure = e;
        if (ChapterCacheService.isConnectionFailure(e)) {
          _availabilityFailure = const ReaderConnectionFailure();
        }
      }
      AppLogger.instance.error('加载章节失败: $e');
      rethrow;
    }
  }

  Future<String> _readLocalBody(
    File file,
    Book book,
    BookChapter chapter,
    EpubConfig config, {
    bool cacheLegacyFullContent = false,
    int? cacheGeneration,
  }) {
    if (_isEpubBook(book)) {
      return _epubParser.getChapterContent(
        file,
        chapter,
        config,
        useDisplayFallback: false,
        useCache: false,
      );
    }
    if (_isPdfBook(book)) return _pdfParser.getChapterContent(file, chapter);
    return _txtParser.getChapterContent(
      file,
      chapter,
      charset: book.charset,
      useDisplayFallback: false,
      cacheLegacyFullContent: cacheLegacyFullContent,
      cacheGeneration: cacheGeneration,
    );
  }

  /// 一次全书搜索结束后释放旧字符偏移兼容缓存。
  void clearSearchTextCache() => _txtParser.clearLegacyContentCache();

  /// 查找只读正文，不通过 loadChapter 改变当前章、预加载或进度。
  ///
  /// 返回值是分页器最终使用的文本坐标（已应用有效替换规则与首段缩进），
  /// 这样搜索跳转、进度与高亮不会因文本长度变化而错位。
  Future<String?> readChapterForSearch(BookChapter chapter) async {
    final book = _currentBook;
    if (book == null || book.bookUrl != chapter.bookUrl) return null;
    final String? body;
    if (chapter.index == _currentChapterIndex &&
        _currentChapterContent != null) {
      // A volume without body is displayed as its synthetic title only; it is
      // not searchable正文 and must not count as searchable coverage.
      if (_currentChapterUsesTitleFallback) return null;
      body = _currentChapterContent;
    } else {
      // Bind the cache generation before path resolution awaits; cancellation
      // during earlier I/O must invalidate this read's cache writes.
      final cacheGeneration = _txtParser.searchCacheGeneration;
      final config = _readConfig;
      final rawBody = _isLocalBook(book)
          ? await _readLocalBody(
              await _getBookFile(book.bookUrl),
              book,
              chapter,
              _epubConfig,
              cacheLegacyFullContent: true,
              cacheGeneration: cacheGeneration,
            )
          : await _cacheService.getCachedOnlineChapter(book, chapter);
      final titleFallback = '　　${chapter.title}';
      if (rawBody == null || rawBody.trim().isEmpty) return null;
      if (chapter.isVolume && rawBody == titleFallback) return null;
      body = await prepareBody(book, rawBody, config);
    }
    if (body == null) return null;
    final rules = await _effectiveReplaceService.getEffectiveRules(
      bookName: chapter.bookName ?? '',
      bookAuthor: chapter.bookAuthor ?? '',
    );
    return _effectiveReplaceService.prepareDisplayContent(body, rules);
  }

  Future<String> prepareBody(Book book, String body, ReadConfig config) async {
    if (config.useReplaceRule == true) {
      body = (await _replaceService.replaceText(
        body,
        book.name,
        book.author,
      )).replacedText;
    }
    if (config.reSegment) body = _reSegmentContent(body);
    if (body.trim().isEmpty) throw const ChapterBodyUnavailable();
    return body;
  }

  Future<bool> isSourceChapterCached(Book book, BookChapter chapter) async =>
      await _cacheService.getCachedOnlineChapter(book, chapter) != null;

  // Adopt the exact chapter that passed the probe and layout checks, without
  // reopening the URL or reading a stale same-URL row after the transaction.
  void adoptSource(
    Book book,
    List<BookChapter> chapters,
    String body, {
    required bool isCurrentChapterCached,
  }) {
    _chapterLoadGeneration++;
    _tocLoadRevision++;
    _openLatest = false;
    _currentBook = book;
    _navigationRevision = reserveNavigationRevision();
    _chapters = List.of(chapters);
    _currentChapterIndex = book.durChapterIndex;
    _currentChapterContent = body;
    _currentChapterUsesTitleFallback = false;
    _availabilityFailure = null;
    final chapter = chapters[_currentChapterIndex];
    _chapters[_currentChapterIndex] = chapter.copyWith(
      isCached: isCurrentChapterCached,
    );
    _readableChapters
      ..clear()
      ..add((chapter.index, chapter.url));
  }

  /// 仅缓存章节内容，不改变当前阅读章节
  ///
  /// 对于远程书籍使用ChapterCacheService，对于本地书籍直接读取并写入缓存文件。
  /// 返回true仅当缓存文件存在且包含内容。
  Future<bool> cacheChapterOnly(int chapterIndex) async {
    final book = _currentBook;
    if (book == null || _chapters.isEmpty) {
      throw Exception('未打开任何书籍或章节列表为空');
    }

    if (chapterIndex < 0 || chapterIndex >= _chapters.length) {
      throw Exception('章节索引超出范围: $chapterIndex');
    }

    // 缓存任务可能在退出阅读器或切换书籍后才完成，
    // 因此在第一个 await 之前快照所有任务输入。
    final bookUrl = book.bookUrl;
    final chapter = _chapters[chapterIndex];
    final nextChapterUrl = chapterIndex + 1 < _chapters.length
        ? _chapters[chapterIndex + 1].url
        : null;
    final epubConfig = _epubConfig;

    try {
      bool cached;
      int? cachedFileSize;
      if (_isLocalBook(book)) {
        final file = await _getBookFile(bookUrl);
        final content = await _readLocalBody(file, book, chapter, epubConfig);
        if (content.trim().isNotEmpty) {
          final filePath = await _cacheService.getChapterCacheFilePath(
            bookUrl,
            chapterIndex,
          );
          final cacheFile = File(filePath);
          await cacheFile.writeAsString(content);
        }

        final cachedPath = await _cacheService.getChapterCacheFilePath(
          bookUrl,
          chapterIndex,
        );
        final cachedFile = File(cachedPath);
        if (await cachedFile.exists()) {
          final cachedContent = await cachedFile.readAsString();
          cached = cachedContent.trim().isNotEmpty;
          if (cached) {
            cachedFileSize = await cachedFile.length();
            await _chapterRepository.updateChapterCacheStatus(
              bookUrl,
              chapterIndex,
              true,
            );
            await _chapterRepository.updateChapter(
              chapter.copyWith(isCached: true, chapterSize: cachedFileSize),
            );
          }
        } else {
          cached = false;
        }
      } else {
        cached = await _cacheService.cacheChapter(
          book,
          chapter,
          nextChapterUrl: nextChapterUrl,
          propagateAuthException: true,
        );
      }

      if (cached) {
        _markChapterCached(book, chapter, chapterSize: cachedFileSize);
      }
      return cached;
    } catch (e) {
      AppLogger.instance.error('缓存章节失败: $e');
      rethrow;
    }
  }

  /// 仅当缓存任务仍属于当前打开的书籍时，回写内存中的章节状态。
  void _markChapterCached(
    Book book,
    BookChapter cachedChapter, {
    int? chapterSize,
  }) {
    if (_currentBook?.bookUrl != book.bookUrl ||
        _currentBook?.origin != book.origin) {
      return;
    }

    final currentIndex = cachedChapter.index;
    if (currentIndex < 0 || currentIndex >= _chapters.length) return;
    final current = _chapters[currentIndex];
    if (current.bookUrl != cachedChapter.bookUrl ||
        current.url != cachedChapter.url ||
        (current.isCached && chapterSize == null)) {
      return;
    }

    _chapters[currentIndex] = _chapters[currentIndex].copyWith(
      isCached: true,
      chapterSize: chapterSize,
    );
  }

  /// Verify only the requested drawer page. A stale read must not overwrite a
  /// manual cache write, a replacement TOC or a source switch at the same URL.
  Future<bool> refreshCacheRange(
    int start,
    int end, {
    required bool Function() isCurrent,
  }) async {
    final book = _currentBook;
    final snapshot = _chapters;
    if (book == null || _isLocalBook(book)) return false;
    var changed = false;
    for (var i = start; i < end && i < snapshot.length; i++) {
      if (!identical(snapshot, _chapters) || !isCurrent()) return false;
      final chapter = snapshot[i];
      final cached = await _cacheService.isOnlineChapterCached(book, chapter);
      if (!identical(snapshot, _chapters) || !isCurrent()) return false;
      if (identical(snapshot[i], chapter) && chapter.isCached != cached) {
        snapshot[i] = chapter.copyWith(isCached: cached);
        changed = true;
      }
    }
    return changed;
  }

  ({int generation, Future<int?> result})? _recovery;

  /// Only the error view needs a nearest offline chapter. Don't block retry
  /// or login on a large sparse directory, or trust an old is_cached bit.
  Future<int?>? get offlineRecovery {
    final book = _currentBook;
    if (book == null || _isLocalBook(book) || currentChapter == null) {
      return null;
    }
    final generation = _chapterLoadGeneration;
    if (_recovery?.generation != generation) {
      _recovery = (
        generation: generation,
        result: _nearestCached(book, generation),
      );
    }
    return _recovery!.result;
  }

  Future<int?> _nearestCached(Book book, int generation) async {
    final chapters = _chapters;
    final current = _currentChapterIndex;
    bool active() =>
        generation == _chapterLoadGeneration && identical(chapters, _chapters);
    if (chapters.length < 2) return null;
    final directory = await _cacheService.getCacheDirectory(book.bookUrl);
    if (await directory.list().isEmpty) return null;
    for (var distance = 1; distance < chapters.length; distance++) {
      for (final index in [current - distance, current + distance]) {
        if (!active()) return null;
        if (index < 0 || index >= chapters.length || chapters[index].isVolume) {
          continue;
        }
        if (await _cacheService.isOnlineChapterCached(book, chapters[index])) {
          return active() ? index : null;
        }
      }
    }
    return null;
  }

  /// 预加载相邻章节
  Future<void> _preloadAdjacentChapters(int currentIndex) async {
    final currentBook = _currentBook;
    final chapters = _chapters;
    final generation = _chapterLoadGeneration;
    if (currentBook == null) return;
    if (currentIndex < 0 || currentIndex >= chapters.length) return;

    final isLocal = _isLocalBook(currentBook);
    File? file;
    bool isEpub = false;
    bool isPdf = false;
    if (isLocal) {
      file = await _getBookFile(currentBook.bookUrl);
      if (generation != _chapterLoadGeneration) return;
      isEpub = _isEpubBook(currentBook);
      isPdf = _isPdfBook(currentBook);
    }

    // 预加载下一章
    if (currentIndex + 1 < chapters.length) {
      final nextChapter = chapters[currentIndex + 1];
      final cachedNext = isLocal
          ? await _cacheService.getCachedChapterContent(
              currentBook.bookUrl,
              currentIndex + 1,
            )
          : await _cacheService.getCachedOnlineChapter(
              currentBook,
              nextChapter,
            );

      if (generation != _chapterLoadGeneration) return;
      if (cachedNext != null && cachedNext.trim().isNotEmpty) {
        if (!isLocal) _markChapterCached(currentBook, nextChapter);
      } else {
        // 异步预加载
        if (isLocal && file != null) {
          await _preloadChapter(
            file,
            nextChapter,
            currentIndex + 1,
            isEpub,
            isPdf,
            charset: currentBook.charset,
          );
        } else {
          // 获取下下章URL（用于多页内容边界检测）
          String? nextNextChapterUrl;
          if (currentIndex + 2 < chapters.length) {
            nextNextChapterUrl = chapters[currentIndex + 2].url;
          }
          final saved = await _cacheService.cacheChapter(
            currentBook,
            nextChapter,
            nextChapterUrl: nextNextChapterUrl,
          );
          if (saved && generation == _chapterLoadGeneration) {
            _markChapterCached(currentBook, nextChapter);
          }
        }
      }
    }

    // 预加载上一章
    if (generation != _chapterLoadGeneration) return;
    if (currentIndex > 0) {
      final prevChapter = chapters[currentIndex - 1];
      final cachedPrev = isLocal
          ? await _cacheService.getCachedChapterContent(
              currentBook.bookUrl,
              currentIndex - 1,
            )
          : await _cacheService.getCachedOnlineChapter(
              currentBook,
              prevChapter,
            );

      if (generation != _chapterLoadGeneration) return;
      if (cachedPrev != null && cachedPrev.trim().isNotEmpty) {
        if (!isLocal) _markChapterCached(currentBook, prevChapter);
      } else {
        // 异步预加载
        if (isLocal && file != null) {
          await _preloadChapter(
            file,
            prevChapter,
            currentIndex - 1,
            isEpub,
            isPdf,
            charset: currentBook.charset,
          );
        } else {
          // 预加载上一章时，当前章节URL就是它的下一章URL
          final prevNextChapterUrl = chapters[currentIndex].url;
          final saved = await _cacheService.cacheChapter(
            currentBook,
            prevChapter,
            nextChapterUrl: prevNextChapterUrl,
          );
          if (saved && generation == _chapterLoadGeneration) {
            _markChapterCached(currentBook, prevChapter);
          }
        }
      }
    }
  }

  /// 异步预加载单个章节
  Future<void> _preloadChapter(
    File file,
    BookChapter chapter,
    int index,
    bool isEpub,
    bool isPdf, {
    String? charset,
  }) async {
    final generation = _chapterLoadGeneration;
    try {
      String content;
      if (isEpub) {
        content = await _epubParser.getChapterContent(
          file,
          chapter,
          _epubConfig,
          useDisplayFallback: false,
          useCache: false,
        );
      } else if (isPdf) {
        content = await _pdfParser.getChapterContent(file, chapter);
      } else {
        content = await _txtParser.getChapterContent(
          file,
          chapter,
          charset: charset,
          useDisplayFallback: false,
        );
      }
      if (content.trim().isEmpty) return;

      // 直接写入缓存文件
      try {
        final filePath = await _cacheService.getChapterCacheFilePath(
          chapter.bookUrl,
          index,
        );
        if (generation != _chapterLoadGeneration) return;
        final cacheFile = File(filePath);
        await cacheFile.writeAsString(content);
      } catch (e) {
        AppLogger.instance.error('预加载缓存失败: $e');
      }
    } catch (e) {
      AppLogger.instance.error('预加载章节失败: ${chapter.title}, $e');
    }
  }

  /// 重新分段内容
  String _reSegmentContent(String content) {
    // 移除过多的空行
    content = content.replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n');

    // 确保段落之间有适当的间距
    final lines = content.split('\n');
    final buffer = StringBuffer();

    for (int i = 0; i < lines.length; i++) {
      // 注意：不要对段落行使用 trim()，否则会把段首缩进用的全角空格（\u3000）删掉。
      final trimmedForCheck = lines[i].trim();
      if (trimmedForCheck.isEmpty) {
        if (i > 0 && i < lines.length - 1) {
          buffer.writeln(); // 保留一个空行
        }
      } else {
        // 仅移除行尾空白，保留行首缩进
        buffer.writeln(lines[i].trimRight());
      }
    }

    // 只清理末尾空白，保留首段缩进；并确保首段缩进兜底存在
    return ChapterTextFormatter.ensureFirstParagraphIndent(
      buffer.toString().trimRight(),
    );
  }

  /// 切换到下一章
  Future<bool> nextChapter() async {
    if (_currentChapterIndex + 1 < _chapters.length) {
      await loadChapter(_currentChapterIndex + 1);
      return true;
    }
    return false;
  }

  /// 切换到上一章
  Future<bool> previousChapter() async {
    if (_currentChapterIndex > 0) {
      await loadChapter(_currentChapterIndex - 1);
      return true;
    }
    return false;
  }

  Future<String> loadOfflineChapter(int index) =>
      _loadChapter(index, cacheOnly: true);

  /// 跳转到指定章节
  Future<void> jumpToChapter(int chapterIndex) async {
    await loadChapter(chapterIndex);
  }

  /// 更新阅读配置
  void updateReadConfig(ReadConfig config) {
    if (_readConfig.reverseToc != config.reverseToc && _chapters.isNotEmpty) {
      _tocLoadRevision++;
      _chapterLoadGeneration++;
      final book = _currentBook!;
      _currentChapterIndex = _chapters.length - 1 - _currentChapterIndex;
      _chapters = _reverseChapters(_chapters);
      _currentBook = book.copyWith(
        durChapterIndex: _currentChapterIndex,
        durChapterTitle: currentChapter?.title,
      );
    }
    _readConfig = config;
  }

  /// Drain writes already submitted for the book before replacing its row.
  Future<void> flushProgress() async {
    await _progressWrites[_currentBook?.bookUrl];
  }

  /// Order an asynchronous chapter move by intent, not by completion time.
  int reserveNavigationRevision() {
    final bookUrl = _currentBook!.bookUrl;
    final revision = (_navigationRevisions[bookUrl] ?? 0) + 1;
    _navigationRevisions[bookUrl] = revision;
    return _navigationIntentRevision = revision;
  }

  /// 保存阅读进度
  Future<void> saveProgress({
    required int chapterIndex,
    required int chapterPos,
    String? chapterTitle,
    bool isLifecycleSave = false,
    int? navigationRevision,
  }) async {
    final book = _currentBook;
    // Never overwrite a real offset with a failed load or title-only volume.
    if (book == null ||
        !currentChapterHasBody ||
        chapterIndex != _currentChapterIndex) {
      return;
    }

    final bookUrl = book.bookUrl;
    final latestRevision = _navigationRevisions[bookUrl] ?? 0;
    if (isLifecycleSave) {
      if (_navigationRevision != latestRevision) return;
    } else {
      if (navigationRevision != null && navigationRevision != latestRevision) {
        return;
      }
      // Invalidate lifecycle snapshots taken before this explicit move commits.
      _navigationRevision = reserveNavigationRevision();
    }
    final title = chapterTitle ?? currentChapter?.title;
    _currentBook = book.copyWith(
      durChapterIndex: chapterIndex,
      durChapterPos: chapterPos,
      durChapterTitle: title,
      durChapterTime: DateTime.now().millisecondsSinceEpoch,
    );

    Future<void> writePosition() async {
      try {
        await _bookRepository.updateBookProgress(
          bookUrl: bookUrl,
          chapterIndex: chapterIndex,
          chapterPos: chapterPos,
          chapterTitle: title,
        );
      } catch (error, stackTrace) {
        AppLogger.instance.error('保存阅读进度失败', error, stackTrace);
      }
    }

    final previous = _progressWrites[bookUrl];
    final write = previous == null
        ? writePosition()
        : previous.then((_) => writePosition());
    _progressWrites[bookUrl] = write;
    try {
      await write;
    } finally {
      if (identical(_progressWrites[bookUrl], write)) {
        _progressWrites.remove(bookUrl);
      }
    }
  }

  /// 更新EPUB配置
  void updateEpubConfig(EpubConfig config) {
    _epubConfig = config;
  }

  /// 获取章节进度百分比
  double getChapterProgress() {
    if (_chapters.isEmpty) return 0.0;
    return (_currentChapterIndex + 1) / _chapters.length;
  }

  /// 获取全书字数统计
  Future<int> getTotalWordCount() async {
    if (_currentBook == null) return 0;

    final file = await _getBookFile(_currentBook!.bookUrl);
    if (_isEpubBook(_currentBook!)) {
      // EPUB字数统计需要加载所有章节
      int totalWords = 0;
      for (int i = 0; i < _chapters.length; i++) {
        try {
          final content = await loadChapter(i);
          if (!_currentChapterUsesTitleFallback) {
            totalWords += _countWords(content);
          }
        } on ChapterBodyUnavailable {
          continue;
        }
      }
      return totalWords;
    } else if (_isPdfBook(_currentBook!)) {
      final stats = await _pdfParser.getFileStats(file);
      return stats.wordCount;
    } else {
      // TXT可以从文件统计信息获取
      final stats = await _txtParser.getFileStats(file);
      return stats.wordCount;
    }
  }

  /// 统计字数
  int _countWords(String content) {
    return content.replaceAll(RegExp(r'\s'), '').length;
  }

  /// 判断是否为EPUB书籍
  bool _isEpubBook(Book book) {
    return book.bookUrl.toLowerCase().endsWith('.epub');
  }

  bool _isPdfBook(Book book) {
    return book.bookUrl.toLowerCase().endsWith('.pdf');
  }

  bool _isLocalBook(Book book) {
    final url = book.bookUrl.toLowerCase().trim();
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return false;
    }
    // 注意：远程书籍的相对链接也可能以 "/" 开头（例如 /html/xxx/），不能据此判断为本地书籍。
    return url.startsWith('file://') ||
        book.origin == 'local' ||
        url.endsWith('.txt') ||
        url.endsWith('.epub') ||
        url.endsWith('.pdf');
  }

  /// 获取书籍文件（处理相对路径和绝对路径）
  ///
  /// 相对路径由 FileService 按导入存储规则解析。
  Future<File> _getBookFile(String bookUrl) {
    final resolver = _resolveBookFile;
    return resolver != null ? resolver(bookUrl) : _fileService.resolveBookFile(bookUrl);
  }

  /// 搜索章节内容
  Future<List<SearchResult>> searchInChapters(String keyword) async {
    if (_currentBook == null || keyword.isEmpty) {
      return [];
    }

    final results = <SearchResult>[];
    final lowercaseKeyword = keyword.toLowerCase();

    for (int i = 0; i < _chapters.length; i++) {
      try {
        final content = await loadChapter(i);
        final lowercaseContent = content.toLowerCase();
        int index = lowercaseContent.indexOf(lowercaseKeyword);

        while (index != -1) {
          // 获取上下文
          final start = (index - 20).clamp(0, content.length);
          final end = (index + keyword.length + 20).clamp(0, content.length);
          final context = content.substring(start, end);

          results.add(
            SearchResult(
              chapterIndex: i,
              chapterTitle: _chapters[i].title,
              position: index,
              context: context,
              keyword: keyword,
            ),
          );

          index = lowercaseContent.indexOf(lowercaseKeyword, index + 1);

          // 限制每章最多10个结果
          if (results.where((r) => r.chapterIndex == i).length >= 10) {
            break;
          }
        }
      } catch (e) {
        AppLogger.instance.error('搜索章节失败: $i, $e');
      }
    }

    return results;
  }

  /// 验证或刷新书籍元数据
  ///
  /// 当元数据无效时,尝试从书源重新获取书籍信息
  /// 返回修复后的 Book 对象,如果修复失败则返回 null
  Future<Book?> _validateOrRefreshMetadata(Book book) async {
    // 通知开始修复元数据
    onMetadataFixingChanged?.call(true, '正在修复目录链接...');

    try {
      // 获取书源
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        book.origin,
      );
      if (bookSource == null) {
        AppLogger.instance.error('[元数据修复] 失败: 书源不存在 (${book.origin})');
        onMetadataFixingChanged?.call(false, '修复失败: 书源不存在');
        return null;
      }

      // 从书源重新获取书籍信息
      onMetadataFixingChanged?.call(true, '正在从书源获取书籍信息...');
      final refreshedBook = await _bookSourceService.getBookInfo(
        bookSource,
        book.bookUrl,
      );

      if (refreshedBook == null) {
        AppLogger.instance.error('[元数据修复] 失败: 无法获取书籍信息');
        onMetadataFixingChanged?.call(false, '修复失败: 无法获取书籍信息');
        return null;
      }

      // 验证刷新后的元数据
      if (!BookMetadataSanitizer.isBookMetadataValid(refreshedBook)) {
        AppLogger.instance.error('[元数据修复] 失败: 刷新后元数据仍然无效');
        AppLogger.instance.debug('[元数据修复] tocUrl: ${refreshedBook.tocUrl}');
        onMetadataFixingChanged?.call(false, '修复失败: 获取的目录链接仍然无效');
        return null;
      }

      // Stage repaired metadata until the complete directory is committed.
      final updatedBook = book.copyWith(
        name: refreshedBook.name,
        author: refreshedBook.author,
        tocUrl: refreshedBook.tocUrl,
        coverUrl: refreshedBook.coverUrl,
        intro: refreshedBook.intro,
        kind: refreshedBook.kind,
        latestChapterTitle: refreshedBook.latestChapterTitle,
        latestChapterTime: refreshedBook.latestChapterTime,
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
      );

      AppLogger.instance.debug('[元数据修复] 成功: ${updatedBook.name}');
      AppLogger.instance.debug('[元数据修复] 修复后 tocUrl: ${updatedBook.tocUrl}');

      // 通知修复成功
      onMetadataFixingChanged?.call(false, null);
      return updatedBook;
    } on NeedsLoginException {
      onMetadataFixingChanged?.call(false, '修复中断: 需要先登录书源');
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (e) {
      AppLogger.instance.debug('[元数据修复] 异常: $e');
      onMetadataFixingChanged?.call(false, '修复失败: $e');
      return null;
    }
  }

  /// 清理缓存
  Future<void> clearCache() async {
    if (_currentBook != null) {
      await _cacheService.clearAllCache(_currentBook!.bookUrl);
    }
    _epubParser.clearCache();
  }

  /// 刷新当前章节内容（强制从网络重新获取）
  Future<String> refreshCurrentChapter({CancelToken? cancelToken}) async {
    _throwIfCancelled(cancelToken);
    if (_currentBook == null || _chapters.isEmpty) {
      throw Exception('未打开任何书籍或章节列表为空');
    }

    return loadChapter(
      _currentChapterIndex,
      // Failed loads retry cache-first, preserving offline downloads.
      forceRefresh: cancelToken != null || _currentChapterContent != null,
      cancelToken: cancelToken,
    );
  }

  bool get canRefetchCurrentChapterOnline {
    final book = _currentBook;
    return book != null && !_isLocalBook(book) && currentChapter != null;
  }

  /// Bypass only this remote chapter's cache, without deleting its old file
  /// before a download succeeds or starting adjacent chapter preloads.
  Future<String> refetchCurrentChapterOnline() {
    if (!canRefetchCurrentChapterOnline) {
      throw StateError('没有可联网重取的章节');
    }
    return _loadChapter(_currentChapterIndex, onlineRefetch: true);
  }

  /// 清除指定书籍的所有缓存
  Future<void> clearBookCache(String bookUrl) async {
    await _cacheService.clearAllCache(bookUrl, throwOnFailure: true);
    AppLogger.instance.debug('已清除书籍缓存: $bookUrl');
  }

  /// 关闭书籍
  void closeBook() {
    _chapterLoadGeneration++;
    _tocLoadRevision++;
    _currentBook = null;
    _chapters = [];
    _currentChapterIndex = 0;
    _currentChapterContent = null;
    _currentChapterUsesTitleFallback = false;
    _availabilityFailure = null;
    _readableChapters.clear();
    _txtParser.clearLegacyContentCache();
  }
}

/// 搜索结果
class SearchResult {
  final int chapterIndex;
  final String chapterTitle;
  final int position;
  final String context;
  final String keyword;

  SearchResult({
    required this.chapterIndex,
    required this.chapterTitle,
    required this.position,
    required this.context,
    required this.keyword,
  });
}
