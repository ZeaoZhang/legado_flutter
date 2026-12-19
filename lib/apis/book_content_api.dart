import 'dart:async';

import 'package:dio/dio.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书籍内容API
/// 负责从书源获取章节内容
///
/// [FIXED] 现在使用 BookSourceService 提供真实的章节内容获取功能
class BookContentApi {
  static const Duration chapterContentTimeout = Duration(seconds: 30);

  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;

  BookContentApi({
    required BookSourceRepository bookSourceRepository,
    required BookSourceService bookSourceService,
  }) : _bookSourceRepository = bookSourceRepository,
       _bookSourceService = bookSourceService;

  /// 获取章节内容
  ///
  /// [book] 书籍信息
  /// [chapter] 章节信息
  /// [nextChapterUrl] 下一章节URL（用于多页内容边界检测）
  /// 返回章节文本内容
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    CancelToken? cancelToken,
  }) async {
    try {
      // 获取书源
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        book.origin,
      );
      if (bookSource == null) {
        throw Exception('书源不存在: ${book.origin}');
      }

      return await _fetchChapterContent(
        bookSource,
        book,
        chapter,
        nextChapterUrl: nextChapterUrl,
        cancelToken: cancelToken,
      );
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (e) {
      if (cancelToken?.isCancelled == true) rethrow;
      AppLogger.instance.error('获取章节内容失败: ${chapter.title}, 错误: $e');
      return null;
    }
  }

  /// 从书源获取章节内容（真实实现）
  ///
  /// 使用 BookSourceService 获取真实的章节内容
  /// 包含完整的错误处理和日志记录
  Future<String?> _fetchChapterContent(
    BookSource bookSource,
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    CancelToken? cancelToken,
  }) async {
    try {
      AppLogger.instance.info('开始获取章节内容: ${book.name} - ${chapter.title}');

      // 调用 BookSourceService 获取真实内容
      final content = await _bookSourceService.getChapterContent(
        bookSource,
        book,
        chapter,
        nextChapterUrl: nextChapterUrl,
        timeout: chapterContentTimeout,
        cancelToken: cancelToken,
      );

      // 对齐 Android：卷标题允许为空内容，不应当作失败。
      if ((content == null || content.isEmpty) && chapter.isVolume) {
        final volumePlaceholder = '　　${chapter.title}';
        AppLogger.instance.debug('卷标题章节返回空内容，使用占位文本: ${chapter.title}');
        return volumePlaceholder;
      }

      if (content == null || content.isEmpty) {
        AppLogger.instance.warning(
          '章节内容为空: ${chapter.title}, URL: ${chapter.url}',
        );
        return null;
      }

      AppLogger.instance.info(
        '成功获取章节内容: ${chapter.title}, 长度: ${content.length} 字符',
      );

      return content;
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } on TimeoutException catch (e) {
      if (cancelToken?.isCancelled == true) rethrow;
      // 超时错误
      AppLogger.instance.error(
        '获取章节内容超时: ${chapter.title}, URL: ${chapter.url}, 错误: $e',
      );
      return null;
    } catch (e) {
      if (cancelToken?.isCancelled == true) rethrow;
      // 其他错误（网络错误、解析错误等）
      AppLogger.instance.error(
        '获取章节内容失败: ${chapter.title}, '
        'URL: ${chapter.url}, '
        '书源: ${bookSource.bookSourceName}, '
        '错误: $e',
      );
      return null;
    }
  }

  /// 批量获取章节内容
  ///
  /// [book] 书籍信息
  /// [chapters] 章节列表
  /// [maxConcurrent] 最大并发数，默认为3
  ///
  /// 返回章节索引到内容的映射，失败的章节不会包含在结果中
  Future<Map<int, String>> getChaptersContent(
    Book book,
    List<BookChapter> chapters, {
    int maxConcurrent = 3,
  }) async {
    final result = <int, String>{};

    if (chapters.isEmpty) {
      return result;
    }

    AppLogger.instance.info(
      '开始批量获取章节内容: ${book.name}, 总计 ${chapters.length} 章',
    );

    // 简单并发控制：将章节分组处理
    for (int i = 0; i < chapters.length; i += maxConcurrent) {
      // 取当前批次的章节
      final batchEnd = (i + maxConcurrent).clamp(0, chapters.length);
      final batch = chapters.sublist(i, batchEnd);

      // 并发获取当前批次
      final futures = batch.map((chapter) async {
        final content = await getChapterContent(book, chapter);
        return MapEntry(chapter.index, content);
      }).toList();

      // 等待当前批次完成
      final batchResults = await Future.wait(futures);

      // 将成功的结果添加到结果集
      for (final entry in batchResults) {
        if (entry.value != null) {
          result[entry.key] = entry.value!;
        }
      }

      AppLogger.instance.info(
        '批次进度: $batchEnd/${chapters.length}, '
        '当前批次成功: ${batchResults.where((e) => e.value != null).length}/${batch.length}',
      );
    }

    AppLogger.instance.info(
      '批量获取完成: ${book.name}, 成功 ${result.length}/${chapters.length} 章',
    );

    return result;
  }
}
