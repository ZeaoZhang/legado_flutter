@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';

class _AllowRealHttpOverrides extends HttpOverrides {}

const bool _runProbe = bool.fromEnvironment(
  'RUN_LONG_CHAIN_PROBE',
  defaultValue: false,
);

const String _sourcePath = String.fromEnvironment(
  'LONG_CHAIN_SOURCE_PATH',
  defaultValue: 'sources/booksource_18.json',
);

const String _keyword = String.fromEnvironment(
  'LONG_CHAIN_KEYWORD',
  defaultValue: '帝皇在上',
);

const int _maxSources = int.fromEnvironment(
  'LONG_CHAIN_MAX_SOURCES',
  defaultValue: 18,
);

void main() {
  if (!_runProbe) return;

  HttpOverrides.global = _AllowRealHttpOverrides();
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'search to content long chain for requested keyword',
    () async {
      final sourceFile = File(_sourcePath);
      expect(sourceFile.existsSync(), isTrue, reason: '书源文件必须存在');

      final raw = jsonDecode(await sourceFile.readAsString()) as List<dynamic>;
      final sources = raw
          .map((item) => BookSource.fromJson(item as Map<String, dynamic>))
          .where((source) => source.enabled)
          .take(_maxSources)
          .toList();
      expect(sources, isNotEmpty);

      final engine = BookSourceEngine(httpClient: HttpClient());
      final hits = <({BookSource source, dynamic book})>[];

      print(
        '[probe] keyword=$_keyword sourcePath=$_sourcePath sources=${sources.length}',
      );
      for (final source in sources) {
        try {
          final results = await engine.searchBooks(
            source,
            _keyword,
            timeout: const Duration(seconds: 18),
          );
          print('[search] ${source.bookSourceName} -> ${results.length}');
          final exactMatches = results
              .where((book) => book.name.trim() == _keyword.trim())
              .toList();
          if (exactMatches.isNotEmpty) {
            final selected = exactMatches.first;
            print(
              '  hit name="${selected.name}" author="${selected.author}" '
              'url="${selected.bookUrl}"',
            );
            hits.add((source: source, book: selected));
          }
        } catch (error) {
          print('[search] ${source.bookSourceName} -> error: $error');
        }
      }

      expect(hits, isNotEmpty, reason: '至少需要一个书源能搜索到 $_keyword');
      final primary = hits.first;
      print(
        '[primary] ${primary.source.bookSourceName} '
        '${primary.source.bookSourceUrl} -> ${primary.book.name}',
      );

      final bookInfo = await engine.getBookInfo(
        primary.source,
        primary.book.bookUrl,
      );
      print(
        '[info] name="${bookInfo.name}" author="${bookInfo.author}" '
        'toc="${bookInfo.tocUrl}"',
      );

      final chapters = await engine.getBookChapters(primary.source, bookInfo);
      print('[chapters] count=${chapters.length}');
      expect(chapters, isNotEmpty, reason: '章节目录不能为空');
      print(
        '  first="${chapters.first.title}" '
        'second="${chapters.length > 1 ? chapters[1].title : ''}" '
        'last="${chapters.last.title}"',
      );

      final firstContent = await engine.getChapterContent(
        primary.source,
        chapters.first,
        book: bookInfo,
        nextChapterUrl: chapters.length > 1 ? chapters[1].url : null,
      );
      print('[content] firstLength=${firstContent.length}');
      expect(firstContent.trim(), isNotEmpty, reason: '第一章正文不能为空');

      if (chapters.length > 1) {
        final secondContent = await engine.getChapterContent(
          primary.source,
          chapters[1],
          book: bookInfo,
          nextChapterUrl: chapters.length > 2 ? chapters[2].url : null,
        );
        print('[content] secondLength=${secondContent.length}');
        expect(secondContent.trim(), isNotEmpty, reason: '第二章正文不能为空');
      }
    },
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
