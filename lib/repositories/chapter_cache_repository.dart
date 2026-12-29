import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cache_key_utils.dart';
import 'package:legado_ios/utils/chapter_body_issue.dart';
import 'package:legado_ios/utils/html_formatter.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';

/// 章节缓存仓储类
/// 扩展章节仓储，增加缓存管理功能
class ChapterCacheRepository extends BaseRepository {
  final ChapterRepository _chapterRepository;

  // Serialize only operations on the same file, including across repository
  // instances. Keep entries only while an operation is queued or running.
  static final _fileOperations = <String, Future<void>>{};

  static Future<T> _withFileOperation<T>(
    File file,
    Future<T> Function() action,
  ) async {
    final path = file.path;
    final previous = _fileOperations[path];
    final done = Completer<void>();
    final tail = done.future;
    _fileOperations[path] = tail;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      if (identical(_fileOperations[path], tail)) _fileOperations.remove(path);
      done.complete();
    }
  }

  static Future<String> _readCachedBody(File file) =>
      _withFileOperation(file, file.readAsString);

  Future<T> withIndexedChapter<T>(
    String bookUrl,
    int index,
    Future<T> Function(File file) operation,
  ) async {
    final file = File(await getChapterCacheFilePath(bookUrl, index));
    return _withFileOperation(file, () => operation(file));
  }

  static final _cacheRevision =
      ValueNotifier<({String? bookUrl, int revision})>((
        bookUrl: null,
        revision: 0,
      ));
  static ValueListenable<({String? bookUrl, int revision})> get cacheRevision =>
      _cacheRevision;

  void notifyDirectoryCleared(String bookUrl) => _notifyCacheChanged(bookUrl);

  static void _notifyCacheChanged([String? bookUrl]) => _cacheRevision.value = (
    bookUrl: bookUrl,
    revision: _cacheRevision.value.revision + 1,
  );

  ChapterCacheRepository({super.databaseService})
    : _chapterRepository = ChapterRepository(databaseService: databaseService),
      _bookRepository = BookRepository(databaseService: databaseService);

  final BookRepository _bookRepository;

  /// 获取书籍的缓存目录
  ///
  /// 使用统一的 MD5 哈希作为目录名，确保与 ChapterCacheService 一致
  Future<Directory> getBookCacheDirectory(String bookUrl) async {
    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(bookUrl);
    final cacheDir = Directory('${appDir.path}/cache/chapters/$safeBookId');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  static String onlineChapterKey(Book book, BookChapter chapter) {
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              book.origin,
              chapter.url,
              chapter.baseUrl,
              chapter.title,
              chapter.isVolume,
              chapter.variable,
            ]),
          ),
        )
        .toString();
  }

  Future<File> _onlineChapterFile(Book book, BookChapter chapter) async {
    final directory = await getBookCacheDirectory(book.bookUrl);
    return _sourceChapterFile(directory, book, chapter);
  }

  File _sourceChapterFile(
    Directory directory,
    Book book,
    BookChapter chapter,
  ) => File('${directory.path}/source_${onlineChapterKey(book, chapter)}.txt');

  /// A known update can predate the locally available TOC.
  Future<bool> hasKnownLatestChapter(Book book) async {
    final title = book.latestChapterTitle?.trim();
    if (title == null || title.isEmpty) return false;
    final rows = await rawQuery(
      '''
      SELECT c.title FROM book_chapters c JOIN books b ON c.book_url = b.book_url
      WHERE c.book_url = ? AND b.origin = ? AND b.toc_url = ?
        AND b.latest_chapter_title = ? AND c.is_volume = 0
      ORDER BY c.index_num DESC LIMIT 1
      ''',
      [book.bookUrl, book.origin, book.tocUrl, book.latestChapterTitle],
    );
    return rows.isNotEmpty && (rows.single['title'] as String).trim() == title;
  }

  // Reuse only stable file metadata across repeated scans of the same book.
  // Never retain chapter text, and never memoize the legacy index fallback.
  static const _verificationLimit = 256;
  final _verifiedFiles = <String, (int, int, DateTime, DateTime)>{};
  String? _verifiedDirectory;

  /// Returns the contiguous offline range, numbered in reader order. Validate
  /// new or changed files up to the first gap, stopping when the card is stale.
  Future<({int current, int end})?> getOfflineReadingRange(
    Book book, {
    required bool reversed,
    bool Function()? isCurrent,
  }) async {
    if (isCurrent?.call() == false) return null;
    final stored = await _bookRepository.getBookByUrl(book.bookUrl);
    if (stored == null ||
        stored.origin != book.origin ||
        stored.tocUrl != book.tocUrl ||
        stored.durChapterIndex != book.durChapterIndex ||
        stored.durChapterTitle != book.durChapterTitle) {
      return null;
    }

    final appDir = await getApplicationDocumentsDirectory();
    final key = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
    final directory = Directory('${appDir.path}/cache/chapters/$key');
    if (!await directory.exists()) return null;
    if (_verifiedDirectory != directory.path) {
      _verifiedFiles.clear();
      _verifiedDirectory = directory.path;
    }
    // A timestamp from the current clock tick cannot distinguish rewrites.
    final stableBefore = DateTime.now().subtract(const Duration(seconds: 1));

    final bounds = await rawQuery(
      'SELECT MAX(index_num) AS last FROM book_chapters WHERE book_url = ?',
      [book.bookUrl],
    );
    final last = bounds.single['last'] as int?;
    if (last == null ||
        book.durChapterIndex < 0 ||
        book.durChapterIndex > last) {
      return null;
    }
    int readerIndex(int sourceIndex) =>
        reversed ? last - sourceIndex : sourceIndex;
    var index = readerIndex(book.durChapterIndex);
    final title = book.durChapterTitle;
    if (title != null) {
      final selected = await _chapterRepository.getChapterByIndex(
        book.bookUrl,
        index,
      );
      if (selected?.title != title) {
        final matches = await rawQuery(
          'SELECT index_num FROM book_chapters WHERE book_url = ? AND title = ? LIMIT 2',
          [book.bookUrl, title],
        );
        if (matches.length != 1) return null;
        index = matches.single['index_num'] as int;
      }
    }

    final current = readerIndex(index) + 1;
    int? end;
    final step = reversed ? -1 : 1;
    var atGap = false;
    while (index >= 0 && index <= last && !atGap) {
      final limit = (index + step * 31).clamp(0, last).toInt();
      final chapters = await _chapterRepository.getChaptersRange(
        book.bookUrl,
        startIndex: reversed ? limit : index,
        endIndex: reversed ? index : limit,
      );
      if (chapters.isEmpty) break;
      for (final chapter in reversed ? chapters.reversed : chapters) {
        if (isCurrent?.call() == false) return null;
        if (chapter.index != index) {
          atGap = true;
          break;
        }
        index += step;
        // Volume headings can be rendered offline without a body. They do
        // not establish availability for the saved chapter or the endpoint.
        if (chapter.isVolume) {
          if (end == null) atGap = true;
          if (atGap) break;
          continue;
        }
        final file = _sourceChapterFile(directory, book, chapter);
        final stat = await file.stat();
        final candidate = stat.type == FileSystemEntityType.notFound
            ? await _findLegacyOnlineChapter(book, chapter, directory)
            : null;
        final cached = candidate == null ? stat : await candidate.stat();
        if (!await _hasReadableBody(
          book,
          chapter,
          candidate ?? file,
          cached,
          stableBefore: stableBefore,
          remember:
              candidate == null &&
              readerIndex(chapter.index) + 1 - current < _verificationLimit,
          isCurrent: isCurrent,
        )) {
          atGap = true;
          break;
        }
        end = readerIndex(chapter.index) + 1;
      }
    }
    if (end == null || isCurrent?.call() == false) return null;
    final fresh = await _bookRepository.getBookByUrl(book.bookUrl);
    if (fresh?.origin != stored.origin ||
        fresh?.tocUrl != stored.tocUrl ||
        fresh?.durChapterIndex != stored.durChapterIndex ||
        fresh?.durChapterTitle != stored.durChapterTitle ||
        fresh?.totalChapterNum != stored.totalChapterNum ||
        fresh?.latestChapterTitle != stored.latestChapterTitle) {
      return null;
    }
    return (current: current, end: end);
  }

  // Check one complete response at a time. A prefix cannot distinguish a
  // gateway page from quoted prose, nor validate a login form split over chunks.
  Future<bool> _hasReadableBody(
    Book book,
    BookChapter chapter,
    File file,
    FileStat stat, {
    required DateTime stableBefore,
    required bool remember,
    bool Function()? isCurrent,
  }) async {
    if (stat.type != FileSystemEntityType.file || stat.size == 0) return false;
    final stamp = (book.type, stat.size, stat.modified, stat.changed);
    if (_verifiedFiles[file.path] == stamp) return true;
    try {
      final body = await _readCachedBody(file);
      if (isCurrent?.call() == false ||
          onlineBodyIssue(book.type, chapter, body) != null) {
        return false;
      }
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
    if (remember &&
        stat.changed.isBefore(stableBefore) &&
        stat.modified.isBefore(stableBefore)) {
      if (_verifiedFiles.length >= _verificationLimit) {
        _verifiedFiles.remove(_verifiedFiles.keys.first);
      }
      _verifiedFiles[file.path] = stamp;
    }
    return true;
  }

  Future<bool> hasReadableOnlineChapter(Book book, BookChapter chapter) async {
    final file = await findOnlineChapter(book, chapter);
    if (file == null) return false;
    return _hasReadableBody(
      book,
      chapter,
      file,
      await file.stat(),
      stableBefore: DateTime.now().subtract(const Duration(seconds: 1)),
      remember: file.uri.pathSegments.last.startsWith('source_'),
    );
  }

  static bool isLikelyBrokenJsonCache(String content) {
    final text = content.trimLeft();
    if (!(text.startsWith('{') || text.startsWith('['))) return false;
    return (text.contains('"comic_chapter"') ||
            text.contains('"comic_id"') ||
            text.contains('"comic_name"') ||
            text.contains('"chapter_id"')) &&
        !text.toLowerCase().contains('<img');
  }

  static ChapterBodyIssue? onlineBodyIssue(
    int type,
    BookChapter chapter,
    String body,
  ) {
    // Volume headings can be rendered without a body, including in image books.
    if (chapter.isVolume &&
        body.trim().isNotEmpty &&
        body.trim() == chapter.title.trim()) {
      return null;
    }
    final issue = ChapterBodyIssue.detect(type, chapter.url, body);
    if (issue != null) return issue;
    if (HtmlFormatter.isFullDocument(body) ||
        body.contains('<img src="[') ||
        body.contains("<img src='[") ||
        isLikelyBrokenJsonCache(body)) {
      return ChapterBodyIssue.invalid;
    }
    return null;
  }

  Future<void> writeOnlineChapter(
    Book book,
    BookChapter chapter,
    String body,
  ) async {
    final issue = onlineBodyIssue(book.type, chapter, body);
    if (issue != null) throw issue;
    final file = await _onlineChapterFile(book, chapter);
    final staging = await file.parent.createTemp('.chapter-');
    try {
      final pending = await File('${staging.path}/body').writeAsString(body);
      final size = await pending.length();
      await _withFileOperation(file, () => pending.rename(file.path));
      _verifiedFiles.remove(file.path);
      _notifyCacheChanged(book.bookUrl);
      final db = await database;
      await db.rawUpdate(
        '''
        UPDATE book_chapters SET is_cached = 1, chapter_size = ?
        WHERE book_url = ? AND url = ? AND base_url = ? AND title = ?
          AND EXISTS (SELECT 1 FROM books b WHERE b.book_url = ? AND b.origin = ?)
        ''',
        [
          size,
          book.bookUrl,
          chapter.url,
          chapter.baseUrl,
          chapter.title,
          book.bookUrl,
          book.origin,
        ],
      );
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<File?> findOnlineChapter(Book book, BookChapter chapter) async {
    final file = await _onlineChapterFile(book, chapter);
    if (await file.exists()) return file;
    return _findLegacyOnlineChapter(book, chapter, file.parent);
  }

  Future<File?> _findLegacyOnlineChapter(
    Book book,
    BookChapter chapter,
    Directory directory,
  ) async {
    // Reader order and refreshed TOCs can both assign a different index.
    final rows = await rawQuery(
      '''
      WITH original_toc AS (
        SELECT index_num, url, base_url, title, is_volume, variable
        FROM legacy_chapter_cache_identity WHERE book_url = ?1
        UNION ALL
        SELECT index_num, url, base_url, title, is_volume, variable
        FROM book_chapters WHERE book_url = ?1 AND NOT EXISTS (
          SELECT 1 FROM legacy_chapter_cache_identity WHERE book_url = ?1
        )
      )
      SELECT index_num FROM original_toc
      WHERE url = ? AND base_url = ? AND title = ? AND is_volume = ?
        AND variable IS ?
        AND NOT EXISTS (SELECT 1 FROM books WHERE book_url = ?1 AND origin != ?)
        AND NOT EXISTS (
          SELECT 1 FROM chapter_cache_source_changes WHERE book_url = ?1
        )
      LIMIT 2
      ''',
      [
        book.bookUrl,
        chapter.url,
        chapter.baseUrl,
        chapter.title,
        chapter.isVolume ? 1 : 0,
        chapter.variable,
        book.origin,
      ],
    );
    if (rows.length != 1) return null;
    final originalIndex = rows.single['index_num'] as int;
    final legacy = File('${directory.path}/chapter_$originalIndex.txt');
    return await legacy.exists() ? legacy : null;
  }

  Future<String?> readOnlineChapter(Book book, BookChapter chapter) async {
    final file = await findOnlineChapter(book, chapter);
    if (file == null) return null;
    // Ignore poisoned legacy and source-keyed files. Never delete by index:
    // a concurrent replacement or a reversed TOC may own the good copy.
    try {
      final body = await _readCachedBody(file);
      return onlineBodyIssue(book.type, chapter, body) == null ? body : null;
    } on PathNotFoundException {
      return null;
    }
  }

  /// 获取所有缓存目录
  Future<Directory> getAllCacheDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final cacheDir = Directory('${appDir.path}/cache/chapters');
    if (!await cacheDir.exists()) {
      await cacheDir.create(recursive: true);
    }
    return cacheDir;
  }

  /// 获取章节缓存文件路径
  Future<String> getChapterCacheFilePath(
    String bookUrl,
    int chapterIndex,
  ) async {
    final cacheDir = await getBookCacheDirectory(bookUrl);
    final legacy = '${cacheDir.path}/chapter_$chapterIndex.txt';
    final book = await _bookRepository.getBookByUrl(bookUrl);
    if (book?.origin == 'local') return legacy;
    if (book != null) {
      final chapter = await _chapterRepository.getChapterByIndex(
        bookUrl,
        chapterIndex,
      );
      if (chapter != null) {
        final cached = await findOnlineChapter(book, chapter);
        if (cached != null) return cached.path;
        return (await _onlineChapterFile(book, chapter)).path;
      }
    }
    if (!await File(legacy).exists()) return legacy;
    final fenced = await rawQuery(
      '''
      SELECT 1 FROM chapter_cache_source_changes WHERE book_url = ?1
      UNION ALL
      SELECT 1 FROM legacy_chapter_cache_identity WHERE book_url = ?1
      LIMIT 1
      ''',
      [bookUrl],
    );
    return fenced.isEmpty
        ? legacy
        : '${cacheDir.path}/unavailable_$chapterIndex.txt';
  }

  /// 获取书籍的缓存信息列表
  Future<List<CacheInfo>> getBookCacheInfoList(String bookUrl) =>
      _cacheFiles(bookUrl, validateBodies: true);

  Future<List<CacheInfo>> _cacheFiles(
    String bookUrl, {
    required bool validateBodies,
  }) async {
    final cacheInfoList = <CacheInfo>[];
    final cacheDir = await getBookCacheDirectory(bookUrl);

    if (!await cacheDir.exists()) {
      return cacheInfoList;
    }

    final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
    final book = await _bookRepository.getBookByUrl(bookUrl);
    if (book != null && book.origin != 'local') {
      for (final chapter in chapters) {
        final file = await findOnlineChapter(book, chapter);
        if (file == null) continue;
        final stat = await file.stat();
        if (stat.type != FileSystemEntityType.file || stat.size == 0) continue;
        if (validateBodies &&
            !await _hasReadableBody(
              book,
              chapter,
              file,
              stat,
              stableBefore: DateTime.now().subtract(const Duration(seconds: 1)),
              remember: false,
            )) {
          continue;
        }
        cacheInfoList.add(
          CacheInfo(
            bookUrl: bookUrl,
            chapterIndex: chapter.index,
            chapterTitle: chapter.title,
            size: stat.size,
            path: file.path,
            createTime: stat.changed,
            lastAccessTime: stat.accessed,
            isCached: true,
          ),
        );
      }
      return cacheInfoList;
    }
    final chapterMap = {for (var c in chapters) c.index: c};

    await for (final entity in cacheDir.list()) {
      if (entity is File && entity.path.endsWith('.txt')) {
        final fileName = entity.path.split('/').last;
        final match = RegExp(r'chapter_(\d+)\.txt').firstMatch(fileName);

        if (match != null) {
          final chapterIndex = int.parse(match.group(1)!);
          final chapter = chapterMap[chapterIndex];
          if (book == null &&
              await getChapterCacheFilePath(bookUrl, chapterIndex) !=
                  entity.path) {
            continue;
          }
          final stat = await entity.stat();

          cacheInfoList.add(
            CacheInfo(
              bookUrl: bookUrl,
              chapterIndex: chapterIndex,
              chapterTitle: chapter?.title,
              size: await entity.length(),
              path: entity.path,
              createTime: stat.changed,
              lastAccessTime: stat.accessed,
              isCached: true,
            ),
          );
        }
      }
    }

    // 按章节索引排序
    cacheInfoList.sort((a, b) => a.chapterIndex.compareTo(b.chapterIndex));
    return cacheInfoList;
  }

  /// 获取单本书的缓存信息
  Future<BookCacheInfo> getBookCacheInfo(Book book) async {
    // Storage accounting covers physical bytes, including unusable files.
    // Do not parse the whole library when listing cache sizes.
    final cacheInfoList = await _cacheFiles(
      book.bookUrl,
      validateBodies: false,
    );
    final totalSize = cacheInfoList.fold<int>(
      0,
      (sum, info) => sum + info.size,
    );

    DateTime? lastCacheTime;
    if (cacheInfoList.isNotEmpty) {
      lastCacheTime = cacheInfoList
          .map((info) => info.createTime)
          .reduce((a, b) => a.isAfter(b) ? a : b);
    }

    return BookCacheInfo(
      bookUrl: book.bookUrl,
      bookName: book.name,
      author: book.author,
      coverUrl: book.coverUrl,
      cacheSize: totalSize,
      cachedChapterCount: cacheInfoList.length,
      totalChapterCount: book.totalChapterNum,
      lastCacheTime: lastCacheTime,
    );
  }

  /// 获取所有书籍的缓存统计
  Future<CacheStatistics> getAllCacheStatistics(List<Book> books) async {
    final bookCaches = <String, BookCacheInfo>{};
    int totalSize = 0;
    int totalFileCount = 0;

    for (final book in books) {
      final bookCacheInfo = await getBookCacheInfo(book);
      if (bookCacheInfo.cachedChapterCount > 0) {
        bookCaches[book.bookUrl] = bookCacheInfo;
        totalSize += bookCacheInfo.cacheSize;
        totalFileCount += bookCacheInfo.cachedChapterCount;
      }
    }

    return CacheStatistics(
      totalSize: totalSize,
      fileCount: totalFileCount,
      bookCount: bookCaches.length,
      bookCaches: bookCaches,
      statisticsTime: DateTime.now(),
    );
  }

  /// 获取缓存的章节索引列表
  Future<List<int>> getCachedChapterIndexes(String bookUrl) async {
    final cacheInfoList = await getBookCacheInfoList(bookUrl);
    return cacheInfoList.map((info) => info.chapterIndex).toList();
  }

  /// 获取未缓存的章节列表
  Future<List<BookChapter>> getUncachedChapters(String bookUrl) async {
    final allChapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
    final cachedIndexes = await getCachedChapterIndexes(bookUrl);
    final cachedSet = cachedIndexes.toSet();

    return allChapters
        .where((chapter) => !cachedSet.contains(chapter.index))
        .toList();
  }

  /// 删除章节缓存文件
  Future<bool> deleteChapterCacheFile(String bookUrl, int chapterIndex) async {
    try {
      final book = await _bookRepository.getBookByUrl(bookUrl);
      final chapter = book == null || book.origin == 'local'
          ? null
          : await _chapterRepository.getChapterByIndex(bookUrl, chapterIndex);
      if (book != null && chapter != null) {
        final file = await _onlineChapterFile(book, chapter);
        if (await file.exists()) await file.delete();
        final legacy = await _findLegacyOnlineChapter(
          book,
          chapter,
          file.parent,
        );
        if (legacy != null) await legacy.delete();
      } else {
        final file = File(await getChapterCacheFilePath(bookUrl, chapterIndex));
        if (await file.exists()) await file.delete();
      }

      // 更新数据库中的缓存状态
      await _chapterRepository.updateChapterCacheStatus(
        bookUrl,
        chapterIndex,
        false,
      );

      return true;
    } catch (e) {
      AppLogger.instance.debug('删除章节缓存文件失败: $e');
      return false;
    } finally {
      _notifyCacheChanged(bookUrl);
    }
  }

  /// 删除书籍的所有缓存文件
  Future<int> deleteAllBookCacheFiles(String bookUrl) async {
    try {
      final cacheDir = await getBookCacheDirectory(bookUrl);
      int deletedCount = 0;

      if (await cacheDir.exists()) {
        await for (final entity in cacheDir.list()) {
          if (entity is File) {
            await entity.delete();
            deletedCount++;
          }
        }
        await cacheDir.delete();
      }

      // 批量更新数据库中的缓存状态
      final chapters = await _chapterRepository.getChaptersByBookUrl(bookUrl);
      final statusMap = <int, bool>{};
      for (final chapter in chapters) {
        statusMap[chapter.index] = false;
      }
      await _chapterRepository.batchUpdateCacheStatus(bookUrl, statusMap);

      return deletedCount;
    } catch (e) {
      AppLogger.instance.debug('删除书籍所有缓存失败: $e');
      return 0;
    } finally {
      _notifyCacheChanged(bookUrl);
    }
  }

  /// 清理所有缓存
  Future<int> clearAllCache() async {
    try {
      final cacheDir = await getAllCacheDirectory();
      int deletedCount = 0;

      if (await cacheDir.exists()) {
        await for (final entity in cacheDir.list(recursive: true)) {
          if (entity is File) {
            await entity.delete();
            deletedCount++;
          }
        }
        // 清空缓存目录
        await cacheDir.delete(recursive: true);
        await cacheDir.create();
      }

      return deletedCount;
    } catch (e) {
      AppLogger.instance.debug('清除所有缓存失败: $e');
      return 0;
    } finally {
      _notifyCacheChanged();
    }
  }

  /// 获取缓存占用空间（字节）
  Future<int> getCacheTotalSize() async {
    try {
      final cacheDir = await getAllCacheDirectory();
      int totalSize = 0;

      if (!await cacheDir.exists()) {
        return 0;
      }

      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File) {
          totalSize += await entity.length();
        }
      }

      return totalSize;
    } catch (e) {
      AppLogger.instance.debug('获取缓存总大小失败: $e');
      return 0;
    }
  }

  /// 验证缓存完整性
  /// 返回损坏的章节索引列表
  Future<List<int>> verifyBookCache(String bookUrl) async {
    final corruptedIndexes = <int>[];
    final cacheInfoList = await getBookCacheInfoList(bookUrl);

    for (final cacheInfo in cacheInfoList) {
      try {
        final file = File(cacheInfo.path);
        if (!await file.exists() || await file.length() == 0) {
          corruptedIndexes.add(cacheInfo.chapterIndex);
        } else {
          // 尝试读取文件内容验证
          await _readCachedBody(file);
        }
      } catch (e) {
        corruptedIndexes.add(cacheInfo.chapterIndex);
      }
    }

    return corruptedIndexes;
  }

  /// 清理损坏的缓存
  Future<int> cleanCorruptedCache(String bookUrl) async {
    final corruptedIndexes = await verifyBookCache(bookUrl);
    int cleanedCount = 0;

    for (final index in corruptedIndexes) {
      if (await deleteChapterCacheFile(bookUrl, index)) {
        cleanedCount++;
      }
    }

    return cleanedCount;
  }

  /// 获取最近未访问的缓存（用于自动清理）
  Future<List<CacheInfo>> getOldCaches(Duration duration) async {
    final oldCaches = <CacheInfo>[];
    final cacheDir = await getAllCacheDirectory();
    final cutoffTime = DateTime.now().subtract(duration);
    final indexedName = RegExp(r'^chapter_(\d+)\.txt$');
    final sourceName = RegExp(r'^source_[a-f0-9]{64}\.txt$');

    if (!await cacheDir.exists()) {
      return oldCaches;
    }

    await for (final bookDir in cacheDir.list(followLinks: false)) {
      if (bookDir is Directory) {
        await for (final entity in bookDir.list(followLinks: false)) {
          if (entity is File && entity.path.endsWith('.txt')) {
            final stat = await entity.stat();
            final lastAccess = stat.accessed;

            if (lastAccess.isBefore(cutoffTime)) {
              final fileName = entity.path.split('/').last;
              final match = indexedName.firstMatch(fileName);
              final isOnline = sourceName.hasMatch(fileName);

              if (match != null || isOnline) {
                final chapterIndex = match == null ? -1 : int.parse(match[1]!);
                oldCaches.add(
                  CacheInfo(
                    bookUrl: '', // 需要从目录名解析
                    chapterIndex: chapterIndex,
                    size: stat.size,
                    path: entity.path,
                    createTime: stat.changed,
                    lastAccessTime: lastAccess,
                    isCached: true,
                  ),
                );
              }
            }
          }
        }
      }
    }

    return oldCaches;
  }

  /// 自动清理旧缓存
  Future<int> autoCleanOldCache(Duration duration) async {
    final oldCaches = await getOldCaches(duration);
    int cleanedCount = 0;

    for (final cache in oldCaches) {
      try {
        final file = File(cache.path);
        // Do not expire a file actively being read or published. Reserve the
        // path before rechecking its age, and hold it through unlink.
        if (_fileOperations.containsKey(file.path)) continue;
        final deleted = await _withFileOperation(file, () async {
          final stat = await file.stat();
          if (stat.type != FileSystemEntityType.file ||
              stat.changed != cache.createTime ||
              stat.accessed != cache.lastAccessTime) {
            return false;
          }
          await file.delete();
          return true;
        });
        if (deleted) cleanedCount++;
      } catch (e) {
        AppLogger.instance.debug('清理旧缓存失败: ${cache.path}, $e');
      }
    }

    if (cleanedCount > 0) _notifyCacheChanged();
    return cleanedCount;
  }

  /// 获取缓存的章节内容（通用方法）
  /// 返回一个包含content字段的对象，用于Web API兼容
  Future<ChapterCache?> get(String bookUrl, int chapterIndex) async {
    try {
      final filePath = await getChapterCacheFilePath(bookUrl, chapterIndex);
      final file = File(filePath);

      if (!await file.exists()) {
        return null;
      }

      final content = await _readCachedBody(file);
      return ChapterCache(content: content);
    } catch (e) {
      AppLogger.instance.debug('获取章节缓存内容失败: $e');
      return null;
    }
  }

  /// 删除所有缓存
  Future<int> deleteAll() async {
    return await clearAllCache();
  }

  /// 删除指定书籍的缓存（别名方法）
  Future<int> deleteByBookUrl(String bookUrl) async {
    return await deleteAllBookCacheFiles(bookUrl);
  }

  /// 获取指定书籍的缓存列表（别名方法）
  Future<List<CacheInfo>> getByBookUrl(String bookUrl) async {
    return await getBookCacheInfoList(bookUrl);
  }
}

/// 章节缓存内容包装类
/// 用于兼容Web API返回格式
class ChapterCache {
  final String? content;

  ChapterCache({this.content});
}
