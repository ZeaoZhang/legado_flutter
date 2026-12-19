import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'dart:math';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/search_content_result.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';

/// 章节读取完成后的分类，用于区分可搜索、无正文和读取失败。
enum SearchChapterReadStatus { content, empty, unreadable }

/// 内容搜索服务
/// 提供全书内容搜索功能，支持普通搜索和正则表达式搜索
class SearchContentService {
  final ChapterCacheService _cacheService = ChapterCacheService();
  final ChapterRepository _chapterRepository = ChapterRepository();

  /// 在单个章节中搜索
  ///
  /// [book] 书籍信息
  /// [chapter] 章节信息
  /// [keyword] 搜索关键词
  /// [caseSensitive] 是否区分大小写
  /// [useRegex] 是否使用正则表达式
  /// 返回该章节中的所有匹配结果
  Future<List<SearchContentResult>> searchInChapter(
    Book book,
    BookChapter chapter,
    String keyword, {
    bool caseSensitive = false,
    bool useRegex = false,
  }) async {
    if (keyword.isEmpty) return [];

    final content = await _cacheService.getCachedOnlineChapter(book, chapter);
    return _matches(
      book,
      chapter,
      keyword,
      content,
      caseSensitive,
      useRegex,
    ).toList();
  }

  Iterable<SearchContentResult> _matches(
    Book book,
    BookChapter chapter,
    String keyword,
    String? content,
    bool caseSensitive,
    bool useRegex,
  ) {
    if (content == null || content.isEmpty) return [];

    // 执行搜索
    if (useRegex) {
      return _searchWithRegex(
        book: book,
        chapter: chapter,
        content: content,
        pattern: keyword,
        caseSensitive: caseSensitive,
      );
    } else {
      return _searchNormal(
        book: book,
        chapter: chapter,
        content: content,
        keyword: keyword,
        caseSensitive: caseSensitive,
      );
    }
  }

  /// 在全书中搜索
  ///
  /// 返回Stream，实时返回搜索结果
  Stream<SearchContentResult> searchInBook(
    Book book,
    String keyword, {
    bool caseSensitive = false,
    bool useRegex = false,
    int? startChapter,
    int? endChapter,
  }) async* {
    if (keyword.isEmpty) return;

    // 获取所有章节
    final chapters = await _chapterRepository.getChaptersByBookUrl(
      book.bookUrl,
    );
    if (chapters.isEmpty) return;

    // 确定搜索范围
    final start = startChapter ?? 0;
    final end = endChapter ?? (chapters.length - 1);

    yield* searchInRange(
      book,
      chapters.skip(start).take(end - start + 1),
      keyword,
      caseSensitive: caseSensitive,
      useRegex: useRegex,
    );
  }

  Stream<SearchContentResult> searchInRange(
    Book book,
    Iterable<BookChapter> chapters,
    String keyword, {
    bool caseSensitive = false,
    bool useRegex = false,
    Future<String?> Function(BookChapter)? readChapter,
    void Function(BookChapter)? onChapterStarted,
    void Function(BookChapter chapter, SearchChapterReadStatus status)?
    onChapterResult,
    bool Function()? cancelled,
  }) async* {
    if (keyword.isEmpty) return;
    final slice = Stopwatch()..start();
    for (final chapter in chapters) {
      if (slice.elapsedMilliseconds >= 8) {
        await Future<void>.delayed(Duration.zero);
        slice.reset();
      }
      if (cancelled?.call() == true) return;
      onChapterStarted?.call(chapter);
      try {
        final content =
            await (readChapter ??
                (chapter) => _cacheService.getCachedOnlineChapter(
                  book,
                  chapter,
                ))(chapter);
        // A cancelled read is not a completed chapter: do not classify it.
        if (cancelled?.call() == true) return;
        final hasContent = content != null && content.isNotEmpty;
        if (!hasContent) {
          onChapterResult?.call(chapter, SearchChapterReadStatus.empty);
          continue;
        }
        // A stream of microtasks alone can starve input on dense chapters.
        for (final result in _matches(
          book,
          chapter,
          keyword,
          content,
          caseSensitive,
          useRegex,
        )) {
          yield result;
          if (slice.elapsedMilliseconds >= 8) {
            await Future<void>.delayed(Duration.zero);
            slice.reset();
          }
          if (cancelled?.call() == true) return;
        }
        // Only report a content chapter as completed after every match has
        // been emitted. Cancelling mid-chapter must not count it as fully
        // searched with partial results.
        if (cancelled?.call() == true) return;
        onChapterResult?.call(chapter, SearchChapterReadStatus.content);
      } catch (e) {
        if (cancelled?.call() == true) return;
        AppLogger.instance.debug('搜索章节失败: ${chapter.title}, 错误: $e');
        onChapterResult?.call(chapter, SearchChapterReadStatus.unreadable);
      }
    }
  }

  /// 普通文本搜索
  Iterable<SearchContentResult> _searchNormal({
    required Book book,
    required BookChapter chapter,
    required String content,
    required String keyword,
    required bool caseSensitive,
  }) sync* {
    // 处理大小写
    final searchText = caseSensitive ? content : content.toLowerCase();
    final searchKeyword = caseSensitive ? keyword : keyword.toLowerCase();

    // 查找所有匹配位置
    int index = 0;
    int resultIndex = 0;

    while (true) {
      index = searchText.indexOf(searchKeyword, index);
      if (index == -1) break;

      // 获取上下文
      final contextData = _getContext(content, index, keyword.length);

      yield SearchContentResult(
        bookName: book.name,
        bookUrl: book.bookUrl,
        chapterIndex: chapter.index,
        chapterTitle: chapter.title,
        position: index,
        context: contextData.context,
        keyword: keyword,
        matchPosition: contextData.matchPosition,
        resultIndex: resultIndex,
      );

      resultIndex++;
      index += keyword.length;
    }
  }

  /// 正则表达式搜索
  Iterable<SearchContentResult> _searchWithRegex({
    required Book book,
    required BookChapter chapter,
    required String content,
    required String pattern,
    required bool caseSensitive,
  }) sync* {
    try {
      final regex = RegExp(pattern, caseSensitive: caseSensitive);

      final matches = regex.allMatches(content);
      int resultIndex = 0;

      for (final match in matches) {
        final matchedText = match.group(0) ?? '';
        final contextData = _getContext(
          content,
          match.start,
          match.end - match.start,
        );

        yield SearchContentResult(
          bookName: book.name,
          bookUrl: book.bookUrl,
          chapterIndex: chapter.index,
          chapterTitle: chapter.title,
          position: match.start,
          context: contextData.context,
          keyword: matchedText,
          matchPosition: contextData.matchPosition,
          resultIndex: resultIndex,
        );

        resultIndex++;
      }
    } catch (e) {
      AppLogger.instance.debug('正则表达式错误: $e');
    }
  }

  /// 提取上下文
  ///
  /// [content] 章节内容
  /// [position] 匹配位置
  /// [length] 匹配长度
  /// 返回上下文和匹配在上下文中的位置
  _ContextData _getContext(String content, int position, int length) {
    const contextLength = 20; // 前后各20字

    final start = max(0, position - contextLength);
    final end = min(content.length, position + length + contextLength);

    String context = content.substring(start, end);
    int matchPosition = position - start;

    // 添加省略号
    if (start > 0) {
      context = '...$context';
      matchPosition += 3;
    }
    if (end < content.length) {
      context = '$context...';
    }

    return _ContextData(context: context, matchPosition: matchPosition);
  }

  /// 获取搜索上下文（带更多控制）
  String getContextString(
    String content,
    int position, {
    int before = 20,
    int after = 20,
  }) {
    final start = max(0, position - before);
    final end = min(content.length, position + after);

    String context = content.substring(start, end);

    if (start > 0) {
      context = '...$context';
    }
    if (end < content.length) {
      context = '$context...';
    }

    return context;
  }
}

/// 上下文数据（内部使用）
class _ContextData {
  final String context;
  final int matchPosition;

  _ContextData({required this.context, required this.matchPosition});
}
