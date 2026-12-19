@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:path/path.dart' as p;

const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

class _AllowRealHttpOverrides extends HttpOverrides {}

Future<BookSource> _loadQidianSource() async {
  final file = _findQidianSourceFile();
  final raw = await file.readAsString();
  final decoded = jsonDecode(raw);

  if (decoded is Map<String, dynamic>) {
    return BookSource.fromJson(decoded);
  }

  if (decoded is List) {
    final sourceJson = decoded.whereType<Map<String, dynamic>>().firstWhere(
      (item) => (item['bookSourceName']?.toString() ?? '').contains('起点'),
      orElse: () => throw StateError('内置书源 fixture 未找到起点中文网'),
    );
    return BookSource.fromJson(sourceJson);
  }

  throw StateError('无法解析起点书源 fixture: ${file.path}');
}

File _findQidianSourceFile() {
  final repoDir = _findRepoRoot();
  final candidates = <File>[
    File('/tmp/qidian_source.json'),
    File(
      p.join(
        repoDir.path,
        'test',
        'fixtures',
        'book_sources',
        'booksource_18.json',
      ),
    ),
    File(p.join(repoDir.path, 'sources', 'booksource_18.json')),
  ];

  return candidates.firstWhere(
    (file) => file.existsSync(),
    orElse: () => throw StateError(
      '未找到起点书源 fixture: ${candidates.map((f) => f.path).join(', ')}',
    ),
  );
}

Directory _findRepoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('未找到仓库根目录: ${Directory.current.path}');
    }
    dir = parent;
  }
}

void main() {
  group('起点活体 fixture', () {
    test('无临时文件时可从仓库内置书源加载起点源', () async {
      final source = await _loadQidianSource();

      expect(source.bookSourceName, contains('起点'));
      expect(source.bookSourceUrl.trim(), isNotEmpty);
      expect(source.searchUrl?.trim(), isNotEmpty);
    });
  });

  if (!_runLiveTests) return;

  HttpOverrides.global = _AllowRealHttpOverrides();
  TestWidgetsFlutterBinding.ensureInitialized();

  late BookSource source;
  late BookSourceEngine engine;

  setUpAll(() async {
    source = await _loadQidianSource();
    source = source.copyWith(
      bookSourceUrl: 'https://m.qidian.com',
      header: jsonEncode({
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
        'Referer': 'https://m.qidian.com/',
      }),
      searchUrl:
          'https://m.qidian.com/soushu/{{key}}.html?pageNum={{page}},{"webView":true}',
      ruleSearch: SearchRule(
        bookList: '@css:div.y-list__item>a[href*="/chapter/"]',
        name: 'h2@text',
        author: '@css:p[class^=_searchBookAuthor]@text',
        intro: '@css:p[class^=_searchBookDesc]@text',
        kind: '@css:div._tags_1lmme_700 p@text',
        bookUrl:
            r'@href##//m.qidian.com/chapter/(\d+)/0/##https://m.qidian.com/book/$1/###',
        coverUrl:
            r'img@data-src##//bookcover.yuewen.com##https://bookcover.yuewen.com###',
      ),
    );
    engine = BookSourceEngine(httpClient: HttpClient());
  });

  test(
    'existing qidian source can search and fetch readable content',
    () async {
      final searchResults = await engine.searchBooks(
        source,
        '斗破苍穹',
        timeout: const Duration(seconds: 25),
      );
      expect(searchResults, isNotEmpty);

      final targetBook = searchResults.firstWhere(
        (book) => book.name.contains('斗破苍穹'),
        orElse: () => searchResults.first,
      );

      final bookInfo = await engine.getBookInfo(source, targetBook.bookUrl);
      expect(bookInfo.name, isNotEmpty);

      final chapters = await engine.getBookChapters(source, bookInfo);
      expect(chapters, isNotEmpty);

      final firstFreeChapter = chapters.firstWhere(
        (chapter) => !chapter.isVip,
        orElse: () => chapters.first,
      );

      final content = await engine.getChapterContent(
        source,
        firstFreeChapter,
        book: bookInfo,
      );

      expect(content, isNotEmpty);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
