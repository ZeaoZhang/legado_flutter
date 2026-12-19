import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/reading/search_result.dart';

/// 全文搜索服务
///
/// 提供章节内和跨章节的文本搜索功能
class SearchService {
  /// 最大上下文长度（匹配文本前后各取的字符数）
  static const int maxContextLength = 30;

  /// 在单个章节中搜索
  ///
  /// [content] 章节内容
  /// [chapter] 章节信息
  /// [pages] 章节的所有分页（用于确定页码）
  /// [query] 搜索关键词
  /// [caseSensitive] 是否区分大小写
  /// [wholeWord] 是否全字匹配
  Future<List<SearchResult>> searchInChapter({
    required String content,
    required BookChapter chapter,
    required List<TextPage> pages,
    required String query,
    bool caseSensitive = false,
    bool wholeWord = false,
  }) async {
    if (query.isEmpty || content.isEmpty) {
      return [];
    }

    // 在后台执行搜索，避免阻塞UI
    return await compute(
      _searchInText,
      _SearchParams(
        content: content,
        chapterIndex: chapter.index,
        chapterTitle: chapter.title,
        pages: pages,
        query: query,
        caseSensitive: caseSensitive,
        wholeWord: wholeWord,
      ),
    );
  }

  /// 在多个章节中搜索（跨章节搜索）
  ///
  /// [contents] 章节内容列表
  /// [chapters] 章节信息列表
  /// [pagesList] 每个章节的分页列表
  /// [query] 搜索关键词
  /// [caseSensitive] 是否区分大小写
  /// [wholeWord] 是否全字匹配
  /// [maxResults] 最大结果数（0表示不限制）
  Future<List<SearchResult>> searchInChapters({
    required List<String> contents,
    required List<BookChapter> chapters,
    required List<List<TextPage>> pagesList,
    required String query,
    bool caseSensitive = false,
    bool wholeWord = false,
    int maxResults = 100,
  }) async {
    final List<SearchResult> allResults = [];

    for (
      int i = 0;
      i < contents.length && i < chapters.length && i < pagesList.length;
      i++
    ) {
      final results = await searchInChapter(
        content: contents[i],
        chapter: chapters[i],
        pages: pagesList[i],
        query: query,
        caseSensitive: caseSensitive,
        wholeWord: wholeWord,
      );

      for (final result in results) {
        if (maxResults > 0 && allResults.length >= maxResults) {
          break;
        }
        allResults.add(result);
      }

      // 如果达到最大结果数，停止搜索
      if (maxResults > 0 && allResults.length >= maxResults) {
        break;
      }
    }

    // 重新编号所有结果
    for (int i = 0; i < allResults.length; i++) {
      allResults[i] = SearchResult(
        query: allResults[i].query,
        chapterIndex: allResults[i].chapterIndex,
        chapterTitle: allResults[i].chapterTitle,
        pageIndex: allResults[i].pageIndex,
        startIndex: allResults[i].startIndex,
        endIndex: allResults[i].endIndex,
        matchedText: allResults[i].matchedText,
        context: allResults[i].context,
        resultNumber: i + 1,
      );
    }

    return allResults;
  }

  /// 构建正则表达式
  static RegExp _buildRegex(String query, bool caseSensitive, bool wholeWord) {
    String pattern = RegExp.escape(query);

    if (wholeWord) {
      pattern = r'\b' + pattern + r'\b';
    }

    return RegExp(pattern, caseSensitive: caseSensitive, multiLine: true);
  }

  /// 提取上下文
  static String _extractContext(String content, int start, int end) {
    final int contextStart = (start - maxContextLength).clamp(
      0,
      content.length,
    );
    final int contextEnd = (end + maxContextLength).clamp(0, content.length);

    String prefix = '';
    String suffix = '';

    if (contextStart > 0) {
      prefix = '...';
    }

    if (contextEnd < content.length) {
      suffix = '...';
    }

    final context = content.substring(contextStart, contextEnd);
    return prefix + context + suffix;
  }

  /// 根据字符索引查找对应的页码
  static int _findPageIndex(int charIndex, List<TextPage> pages) {
    for (int i = 0; i < pages.length; i++) {
      if (charIndex >= pages[i].textStart && charIndex <= pages[i].textEnd) {
        return i;
      }
    }
    // 如果找不到，返回最后一页
    return pages.isEmpty ? 0 : pages.length - 1;
  }
}

/// 搜索参数（用于 compute 隔离）
class _SearchParams {
  final String content;
  final int chapterIndex;
  final String chapterTitle;
  final List<TextPage> pages;
  final String query;
  final bool caseSensitive;
  final bool wholeWord;

  const _SearchParams({
    required this.content,
    required this.chapterIndex,
    required this.chapterTitle,
    required this.pages,
    required this.query,
    required this.caseSensitive,
    required this.wholeWord,
  });
}

/// 在文本中搜索（隔离函数，用于后台执行）
List<SearchResult> _searchInText(_SearchParams params) {
  final results = <SearchResult>[];

  final regex = SearchService._buildRegex(
    params.query,
    params.caseSensitive,
    params.wholeWord,
  );

  final matches = regex.allMatches(params.content);

  int resultNumber = 1;
  for (final match in matches) {
    final start = match.start;
    final end = match.end;
    final matchedText = match.group(0) ?? '';

    // 提取上下文
    final context = SearchService._extractContext(params.content, start, end);

    // 查找页码
    final pageIndex = SearchService._findPageIndex(start, params.pages);

    results.add(
      SearchResult(
        query: params.query,
        chapterIndex: params.chapterIndex,
        chapterTitle: params.chapterTitle,
        pageIndex: pageIndex,
        startIndex: start,
        endIndex: end,
        matchedText: matchedText,
        context: context,
        resultNumber: resultNumber++,
      ),
    );
  }

  return results;
}
