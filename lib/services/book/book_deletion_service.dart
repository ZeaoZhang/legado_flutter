import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/text_annotation_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/repositories/read_record_repository.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书籍删除服务
///
/// 负责彻底删除书籍及其所有关联数据：
/// - 数据库记录（书籍、章节、书签、注释、阅读进度等）
/// - 本地文件（如果是本地书籍）
/// - 缓存文件（章节内容缓存）
/// - 封面图片（自定义封面）
class BookDeletionService {
  static const String _tag = 'BookDeletionService';

  final BookRepository _bookRepository;
  final ChapterRepository _chapterRepository;
  final ChapterCacheRepository _chapterCacheRepository;
  final BookmarkRepository _bookmarkRepository;
  final TextAnnotationRepository _annotationRepository;
  final ReadingStatsRepository _statsRepository;
  final ReadRecordRepository _readRecordRepository;
  final FileService _fileService = FileService();

  BookDeletionService({
    required DatabaseService databaseService,
    BookRepository? bookRepository,
    ChapterRepository? chapterRepository,
    ChapterCacheRepository? chapterCacheRepository,
    BookmarkRepository? bookmarkRepository,
    TextAnnotationRepository? annotationRepository,
    ReadingStatsRepository? statsRepository,
    ReadRecordRepository? readRecordRepository,
  }) : _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService),
       _chapterRepository =
           chapterRepository ??
           ChapterRepository(databaseService: databaseService),
       _chapterCacheRepository =
           chapterCacheRepository ??
           ChapterCacheRepository(databaseService: databaseService),
       _bookmarkRepository =
           bookmarkRepository ??
           BookmarkRepository(databaseService: databaseService),
       _annotationRepository =
           annotationRepository ??
           TextAnnotationRepository(databaseService: databaseService),
       _statsRepository =
           statsRepository ??
           ReadingStatsRepository(databaseService: databaseService),
       _readRecordRepository =
           readRecordRepository ??
           ReadRecordRepository(databaseService: databaseService);

  /// 删除单本书籍
  ///
  /// [book] 要删除的书籍对象
  /// [deleteOriginalFile] 是否删除原始文件（仅对本地书籍有效）
  ///
  /// 返回是否删除成功
  Future<bool> deleteBook(Book book, {bool deleteOriginalFile = false}) async {
    try {
      AppLogger.instance.info('[$_tag] 开始删除书籍: ${book.name} (${book.bookUrl})');

      // 1. 删除章节缓存
      await _deleteChapterCache(book);

      // 2. 删除章节列表
      await _deleteChapters(book.bookUrl);

      // 3. 删除书签
      await _deleteBookmarks(book.bookUrl);

      // 4. 删除注释/标注
      await _deleteAnnotations(book.bookUrl);

      // 5. 删除阅读记录
      await _deleteReadRecords(book.bookUrl);

      // 6. 删除阅读统计
      await _deleteReadingStats(book.bookUrl);

      // 7. 删除自定义封面
      await _deleteCustomCover(book);

      // 8. 如果是本地书籍，删除本地文件
      if (book.origin == 'local' && deleteOriginalFile) {
        await _deleteLocalFile(book);
      }

      // 9. 最后删除书籍记录
      await _bookRepository.deleteBook(book.bookUrl);

      AppLogger.instance.info('[$_tag] 书籍删除成功: ${book.name}');
      return true;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 删除书籍失败: ${book.name}', e, stackTrace);
      return false;
    }
  }

  /// 批量删除书籍
  ///
  /// [books] 要删除的书籍列表
  /// [deleteOriginalFile] 是否删除原始文件（仅对本地书籍有效）
  ///
  /// 返回删除结果：{成功数量, 失败数量, 失败的书籍名称列表}
  Future<Map<String, dynamic>> deleteBooks(
    List<Book> books, {
    bool deleteOriginalFile = false,
  }) async {
    int successCount = 0;
    int failureCount = 0;
    final List<String> failedBooks = [];
    final failedBookUrls = <String>[];

    AppLogger.instance.info('[$_tag] 开始批量删除 ${books.length} 本书籍');

    for (final book in books) {
      final success = await deleteBook(
        book,
        deleteOriginalFile: deleteOriginalFile,
      );
      if (success) {
        successCount++;
      } else {
        failureCount++;
        failedBooks.add(book.name);
        failedBookUrls.add(book.bookUrl);
      }
    }

    AppLogger.instance.info(
      '[$_tag] 批量删除完成: 成功 $successCount, 失败 $failureCount',
    );

    return {
      'successCount': successCount,
      'failureCount': failureCount,
      'failedBooks': failedBooks,
      'failedBookUrls': failedBookUrls,
    };
  }

  /// 清除书籍缓存（不删除书籍记录）
  ///
  /// [book] 要清除缓存的书籍
  Future<void> clearBookCache(Book book) async {
    try {
      AppLogger.instance.info('[$_tag] 清除书籍缓存: ${book.name}');

      // 删除章节缓存
      await _deleteChapterCache(book);

      AppLogger.instance.info('[$_tag] 缓存清除成功: ${book.name}');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 清除缓存失败: ${book.name}', e, stackTrace);
      rethrow;
    }
  }

  /// 批量清除缓存
  Future<void> clearBooksCache(List<Book> books) async {
    AppLogger.instance.info('[$_tag] 开始批量清除 ${books.length} 本书籍的缓存');

    for (final book in books) {
      try {
        await clearBookCache(book);
      } catch (e) {
        AppLogger.instance.error('[$_tag] 清除 ${book.name} 缓存失败', e);
        // 继续处理下一本书
      }
    }

    AppLogger.instance.info('[$_tag] 批量清除缓存完成');
  }

  // ===== 私有辅助方法 =====

  /// 删除章节列表
  Future<void> _deleteChapters(String bookUrl) async {
    try {
      await _chapterRepository.deleteChaptersByBookUrl(bookUrl);
      AppLogger.instance.debug('[$_tag] 已删除章节列表: $bookUrl');
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除章节列表失败: $bookUrl', e);
    }
  }

  /// 删除章节缓存
  Future<void> _deleteChapterCache(Book book) async {
    try {
      // 1. 删除数据库中的缓存记录
      await _chapterCacheRepository.deleteByBookUrl(book.bookUrl);

      // 2. 删除文件系统中的缓存文件
      await _fileService.clearBookCache(book.bookUrl);

      AppLogger.instance.debug('[$_tag] 已删除章节缓存: ${book.name}');
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除章节缓存失败: ${book.name}', e);
    }
  }

  /// 删除书签
  Future<void> _deleteBookmarks(String bookUrl) async {
    try {
      await _bookmarkRepository.deleteBookmarksByBookUrl(bookUrl);
      AppLogger.instance.debug('[$_tag] 已删除书签: $bookUrl');
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除书签失败: $bookUrl', e);
    }
  }

  /// 删除注释/标注
  Future<void> _deleteAnnotations(String bookUrl) async {
    try {
      await _annotationRepository.deleteBookAnnotations(bookUrl);
      AppLogger.instance.debug('[$_tag] 已删除注释: $bookUrl');
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除注释失败: $bookUrl', e);
    }
  }

  /// 删除阅读记录
  Future<void> _deleteReadRecords(String bookUrl) async {
    try {
      await _readRecordRepository.deleteReadRecord(bookUrl);
      AppLogger.instance.debug('[$_tag] 已删除阅读记录: $bookUrl');
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除阅读记录失败: $bookUrl', e);
    }
  }

  /// 删除阅读统计
  Future<void> _deleteReadingStats(String bookUrl) async {
    try {
      await _statsRepository.deleteReadingStats(bookUrl);
      AppLogger.instance.debug('[$_tag] 已删除阅读统计: $bookUrl');
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除阅读统计失败: $bookUrl', e);
    }
  }

  /// 删除自定义封面
  Future<void> _deleteCustomCover(Book book) async {
    try {
      if (book.customCoverUrl != null && book.customCoverUrl!.isNotEmpty) {
        final coverFile = File(book.customCoverUrl!);
        if (await coverFile.exists()) {
          await coverFile.delete();
          AppLogger.instance.debug('[$_tag] 已删除自定义封面: ${book.customCoverUrl}');
        }
      }
    } catch (e) {
      AppLogger.instance.warning('[$_tag] 删除自定义封面失败: ${book.name}', e);
    }
  }

  /// 删除本地文件
  Future<void> _deleteLocalFile(Book book) async {
    try {
      File bookFile;

      // 检查是否为绝对路径
      if (book.bookUrl.startsWith('/')) {
        bookFile = File(book.bookUrl);
      } else {
        // 相对路径，需要拼接 Documents 目录
        final appDocDir = await _fileService.getAppDocumentsDirectory();
        final absolutePath = path.join(appDocDir.path, book.bookUrl);
        bookFile = File(absolutePath);
      }

      if (await bookFile.exists()) {
        await bookFile.delete();
        AppLogger.instance.info('[$_tag] 已删除本地文件: ${book.bookUrl}');
      } else {
        AppLogger.instance.warning('[$_tag] 本地文件不存在: ${book.bookUrl}');
      }
    } catch (e) {
      AppLogger.instance.error('[$_tag] 删除本地文件失败: ${book.bookUrl}', e);
    }
  }
}
