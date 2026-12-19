@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;

import 'package:test/test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';

class _AllowRealHttpOverrides extends HttpOverrides {}

void main() {
  if (_shouldSkipOnCi) return;

  test(
    '实时诊断 1046 神漫画图片请求',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = _AllowRealHttpOverrides();

      try {
        final file = File(_resolve1046SourceFilePath());
        expect(await file.exists(), isTrue, reason: '缺少 1046 书源文件');

        final text = await file.readAsString();
        final data = jsonDecode(text) as List<dynamic>;
        final sources = data
            .map((e) => BookSource.fromJson(e as Map<String, dynamic>))
            .toList();

        final source = sources.firstWhere(
          (s) =>
              s.bookSourceName.contains('神漫画') &&
              s.bookSourceName.contains('Haxc1107'),
        );

        final engine = BookSourceEngine();
        final List<SearchBook> search = await engine.searchBooks(
          source,
          '网游之近战法师',
          page: 1,
        );
        expect(search.isNotEmpty, isTrue, reason: '搜索无结果');

        final picked = search.firstWhere(
          (b) => b.name.contains('网游之近战法师'),
          orElse: () => search.first,
        );

        // ignore: avoid_print
        print('PICKED=${picked.name} URL=${picked.bookUrl}');

        final Book book = await engine.getBookInfo(source, picked.bookUrl);
        final List<BookChapter> chapters = await engine.getBookChapters(
          source,
          book,
        );
        expect(chapters.isNotEmpty, isTrue, reason: '目录为空');

        final chapter = chapters.first;
        final content = await engine.getChapterContent(
          source,
          chapter,
          book: book,
        );
        expect(content.isNotEmpty, isTrue, reason: '正文为空');
        // ignore: avoid_print
        print('CONTENT_LEN=${content.length}');

        final imageRequests = MangaImageParser.parse(content);
        expect(imageRequests.isNotEmpty, isTrue, reason: '未解析到图片');
        // ignore: avoid_print
        print('IMAGE_COUNT=${imageRequests.length}');

        final first = imageRequests.first;
        // ignore: avoid_print
        print('FIRST_URL=${first.imageUrl}');
        // ignore: avoid_print
        print('FIRST_HEADERS=${jsonEncode(first.httpHeaders)}');

        final withoutHeaders = await _requestStatus(first.imageUrl, null);
        final withHeaders = await _requestStatus(
          first.imageUrl,
          first.httpHeaders,
        );

        // ignore: avoid_print
        print(
          'WITHOUT_HEADERS status=${withoutHeaders.statusCode} ct=${withoutHeaders.contentType} bytes=${withoutHeaders.bodyBytes} error=${withoutHeaders.error ?? ''}',
        );
        // ignore: avoid_print
        print(
          'WITH_HEADERS status=${withHeaders.statusCode} ct=${withHeaders.contentType} bytes=${withHeaders.bodyBytes} error=${withHeaders.error ?? ''}',
        );
      } finally {
        HttpOverrides.global = previousOverrides;
      }
    },
    tags: ['network', 'integration', 'js'],
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

String _resolve1046SourceFilePath() {
  final candidates = <String>[
    '../tmp_source_1046_latest.json',
    'tmp_source_1046_latest.json',
    'sources/booksource_1046.json',
    '../sources/booksource_1046.json',
  ];

  // 从 git worktree 解析主仓库根目录，补充主仓库 sources/ 候选
  final mainRepoRoot = _findMainRepoRoot();
  if (mainRepoRoot != null) {
    candidates.add(p.join(mainRepoRoot, 'sources', 'booksource_1046.json'));
  }

  for (final candidate in candidates) {
    final filePath = File(candidate).absolute.path;
    if (File(filePath).existsSync()) {
      return filePath;
    }
  }

  return File(candidates.first).absolute.path;
}

String? _findMainRepoRoot() {
  final gitFile = File(p.join(Directory.current.path, '.git'));
  if (!gitFile.existsSync()) return null;
  final content = gitFile.readAsStringSync().trim();
  if (!content.startsWith('gitdir: ')) return null;
  final gitDir = content.substring(7).trim();
  // gitDir = .../repo/.git/worktrees/<name>
  // 向上 3 层：worktrees/ → .git/ → repo root
  return p.dirname(p.dirname(p.dirname(gitDir)));
}

Future<_StatusResult> _requestStatus(
  String url,
  Map<String, String>? headers,
) async {
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 10);
  client.userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36';
  try {
    final req = await client.getUrl(Uri.parse(url));
    headers?.forEach((k, v) {
      req.headers.set(k, v);
    });
    final resp = await req.close();
    final bytes = await resp.fold<int>(0, (sum, part) => sum + part.length);
    return _StatusResult(
      statusCode: resp.statusCode,
      contentType: resp.headers.contentType?.mimeType ?? '',
      bodyBytes: bytes,
    );
  } catch (e) {
    return _StatusResult(
      statusCode: -1,
      contentType: '',
      bodyBytes: 0,
      error: e.toString(),
    );
  } finally {
    client.close(force: true);
  }
}

class _StatusResult {
  final int statusCode;
  final String contentType;
  final int bodyBytes;
  final String? error;

  const _StatusResult({
    required this.statusCode,
    required this.contentType,
    required this.bodyBytes,
    this.error,
  });
}

bool get _shouldSkipOnCi =>
    Platform.environment['CI'] == 'true' ||
    Platform.environment['GITHUB_ACTIONS'] == 'true';
