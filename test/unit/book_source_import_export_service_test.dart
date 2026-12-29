import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

Future<Database> openImportTestDatabase() => openDatabase(
  inMemoryDatabasePath,
  version: 1,
  onCreate: (db, _) => db.execute('''
    CREATE TABLE book_sources (
      book_source_url TEXT PRIMARY KEY,
      book_source_name TEXT NOT NULL,
      book_source_group TEXT,
      book_source_type INTEGER NOT NULL DEFAULT 0,
      book_url_pattern TEXT,
      custom_order INTEGER NOT NULL DEFAULT 0,
      enabled INTEGER NOT NULL DEFAULT 1,
      enabled_explore INTEGER NOT NULL DEFAULT 1,
      js_lib TEXT,
      enabled_cookie_jar INTEGER NOT NULL DEFAULT 1,
      concurrent_rate TEXT,
      weight INTEGER NOT NULL DEFAULT 0,
      respond_time INTEGER NOT NULL DEFAULT 5000,
      book_source_comment TEXT,
      last_update_time INTEGER NOT NULL DEFAULT 0,
      variable_comment TEXT,
      variable TEXT,
      header TEXT,
      login_url TEXT,
      login_ui TEXT,
      login_check_js TEXT,
      cover_decode_js TEXT,
      search_url TEXT,
      explore_url TEXT,
      explore_screen TEXT,
      rule_search TEXT,
      rule_explore TEXT,
      rule_book_info TEXT,
      rule_toc TEXT,
      rule_content TEXT
    )
  '''),
);

class _FailingLookupDatabase extends Fake implements Database {
  int lookupCalls = 0;

  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    lookupCalls++;
    throw StateError('storage unavailable');
  }
}

class _LookupDatabaseService extends Fake implements DatabaseService {
  _LookupDatabaseService(this.db);

  final Database db;

  @override
  Future<Database> get database async => db;
}

class SyntheticImportDownload implements HttpClientAdapter {
  SyntheticImportDownload(this.body, {this.contentType});

  final String body;
  final String? contentType;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        if (contentType != null) Headers.contentTypeHeader: [contentType!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const downloadUrl = 'https://download.example/sources.json';
  const json = '{"bookSourceUrl":"https://source.example"}';

  for (final mime in [
    'application/json; charset=UTF-8',
    'application/vnd.example+json',
    'text/plain',
    'application/octet-stream',
    null,
  ]) {
    test('download preserves JSON served as $mime', () async {
      final service = BookSourceImportExportService(
        databaseService: DatabaseService(),
        httpClientAdapter: SyntheticImportDownload(json, contentType: mime),
      );
      addTearDown(service.dispose);
      expect(await service.fetchContentFromUrl(downloadUrl), json);
    });
  }

  for (final mime in ['Text/HTML; charset=UTF-8', 'application/xhtml+xml']) {
    test('download rejects $mime before parsing a URL-only body', () async {
      final service = BookSourceImportExportService(
        databaseService: DatabaseService(),
        httpClientAdapter: SyntheticImportDownload(
          'https://source.example',
          contentType: mime,
        ),
      );
      addTearDown(service.dispose);
      final result = await service.importFromUrl(downloadUrl);
      expect(result.success, isFalse);
      expect(result.message, contains('HTML'));
    });
  }

  test('malformed download authority fails before making a request', () async {
    final adapter = SyntheticImportDownload(json);
    final service = BookSourceImportExportService(
      databaseService: DatabaseService(),
      httpClientAdapter: adapter,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.fetchContentFromUrl('https://download.example:/sources.json'),
      throwsFormatException,
    );
    expect(adapter.requests, 0);
  });

  test(
    'preview reports one actionable error when conflict lookup fails',
    () async {
      final db = _FailingLookupDatabase();
      final service = BookSourceImportExportService(
        databaseService: _LookupDatabaseService(db),
      );
      addTearDown(service.dispose);

      final invalid = await service.parseAndPreview(
        'https://bad%20host.example\nhttps:///no-host',
      );
      expect(invalid.items, isEmpty);
      expect(invalid.errors, [contains('第1行'), contains('第2行')]);
      expect(db.lookupCalls, 0);

      final result = await service.parseAndPreview(
        'not a URL\nhttps://one.example\nhttps://two.example',
      );
      expect(result.items, isEmpty);
      expect(result.errors.single, allOf(contains('数据库'), contains('重试')));
      expect(db.lookupCalls, 1);
    },
  );

  group('book source import', () {
    late Database db;
    late DatabaseService databaseService;
    late BookSourceImportExportService service;
    const config = ImportExportConfig(validateSources: true);

    setUp(() async {
      db = await openImportTestDatabase();
      databaseService = DatabaseService.instance;
      await databaseService.setTestDatabase(db);
      service = BookSourceImportExportService(databaseService: databaseService);
    });

    tearDown(() async {
      service.dispose();
      databaseService.clearTestDatabase();
      await db.close();
    });

    for (final (content, error) in [
      ('{broken\nhttps://otherwise-valid.example', 'JSON 格式错误'),
      ('[\nhttps://otherwise-valid.example', 'JSON 格式错误'),
      ('<html>\nhttps://otherwise-valid.example\n</html>', 'HTML'),
      ('http:///no-host', '第1行'),
      ('https://one.example https://two.example', '第1行'),
      ('https://invalid.example/%zz', '第1行'),
      ('https://bad%20host.example/path', 'HTTP(S)'),
      ('https://bad%09host.example/path', 'HTTP(S)'),
      ('https://bad%2Fhost.example/path', 'HTTP(S)'),
      ('https://[2001:db8:::1]/path', 'HTTP(S)'),
      ('{"bookSourceUrl":"https://bad%20host.example"}', 'HTTP(S)'),
      ('{"bookSourceUrl":null}', 'HTTP(S)'),
      ('[]', '没有找到书源'),
    ]) {
      test('rejects $content without writing a row', () async {
        final preview = await service.parseAndPreview(content);
        expect(preview.items, isEmpty);
        expect(preview.errors.first, contains(error));

        final result = await service.importFromContent(content, config, null);
        expect(result.success, isFalse);
        expect(result.message, preview.errors.first);
        expect(await db.query('book_sources'), isEmpty);
      });
    }

    test(
      'direct file import rejects broken JSON and accepts URL text',
      () async {
        final directory = await Directory.systemTemp.createTemp(
          'source-import-',
        );
        addTearDown(() => directory.delete(recursive: true));
        final file = File('${directory.path}/sources.txt');
        await file.writeAsString('[broken\nhttps://source.example');
        final invalid = await service.importFromFile(filePath: file.path);
        expect(invalid.success, isFalse);
        expect(invalid.message, contains('JSON 格式错误'));
        expect(await db.query('book_sources'), isEmpty);

        await file.writeAsString('https://source.example');
        final valid = await service.importFromFile(filePath: file.path);
        expect(valid.success, isTrue, reason: valid.errors.join('; '));
        expect(
          (await db.query('book_sources')).single['book_source_url'],
          'https://source.example',
        );
      },
    );

    for (final (label, content, urls, errors) in [
      (
        'single JSON object',
        '{"bookSourceUrl":" https://one.example ","bookSourceName":"One"}',
        ['https://one.example'],
        <String>[],
      ),
      (
        'valid JSON array',
        '[{"bookSourceUrl":"https://one.example"},'
            '{"bookSourceUrl":"http://two.example"}]',
        ['https://one.example', 'http://two.example'],
        <String>[],
      ),
      (
        'valid hosts and escaped paths and queries',
        'https://[2001:db8::1]:8443/a%20b?q=x%09y\n'
            'https://source.example/a%2Fb?q=x%23y',
        [
          'https://[2001:db8::1]:8443/a%20b?q=x%09y',
          'https://source.example/a%2Fb?q=x%23y',
        ],
        <String>[],
      ),
      (
        'valid URL text',
        'https://one.example/a?q=1\nhttp://two.example',
        ['https://one.example/a?q=1', 'http://two.example'],
        <String>[],
      ),
      (
        'mixed JSON array',
        '[{"bookSourceUrl":"https://one.example"},false,'
            '{"bookSourceUrl":42},{"bookSourceUrl":"ftp://bad.example"},'
            '{"bookSourceUrl":"https:///no-host"},'
            '{"bookSourceUrl":"http://two.example","bookSourceName":42,'
            '"book_source_url":"file:///ignored"}]',
        ['https://one.example', 'http://two.example'],
        ['第2个书源', '第3个书源', '第4个书源', '第5个书源'],
      ),
      (
        'raw URL authority syntax',
        'http://127.0.0.1:00080/a%2Fb?q=%3F%23\n'
            'https://book-source.example.:65535/path\n'
            'https://%65xample.test\n'
            'https://bad_host.example\n'
            'https://bad..example\n'
            'https://-bad.example\n'
            'https://256.0.0.1\n'
            'https://127.1\n'
            'https://[2001:db8:::1]\n'
            'https://source.example:\n'
            'https://source.example:+443\n'
            'https://source.example:0x1bb\n'
            'https://source.example:65536\n'
            'https://source.example:0',
        [
          'http://127.0.0.1:00080/a%2Fb?q=%3F%23',
          'https://book-source.example.:65535/path',
        ],
        [for (var line = 3; line <= 14; line++) '第$line行'],
      ),
      (
        'one URL per line',
        ' https://one.example/a?q=1 \r\n\r\nnot a URL\r\nhttp://two.example',
        ['https://one.example/a?q=1', 'http://two.example'],
        ['第3行'],
      ),
    ]) {
      test('previews and persists only valid entries from $label', () async {
        final preview = await service.parseAndPreview(content);
        expect(preview.items.map((item) => item.source.bookSourceUrl), urls);
        expect(preview.errors, hasLength(errors.length));
        for (var i = 0; i < errors.length; i++) {
          expect(preview.errors[i], contains(errors[i]));
        }
        expect(preview.items.first.validationWarnings, isNotEmpty);
        expect(await db.query('book_sources'), isEmpty);

        final result = await service.importFromContent(content, config, null);
        expect(result.success, isTrue, reason: result.errors.join('; '));
        expect(result.successCount, urls.length);
        expect(result.failedCount, errors.length);
        expect(result.errors, preview.errors);
        expect(result.warnings, isNotEmpty);
        final sources = await BookSourceRepository(
          databaseService: databaseService,
        ).getAllBookSources();
        expect(
          sources.map((source) => source.bookSourceUrl),
          unorderedEquals(urls),
        );
      });
    }

    test(
      'unchanged imported rules are skipped but a changed rule is selected',
      () async {
        final source = BookSource(
          bookSourceUrl: 'https://roundtrip.example',
          bookSourceName: 'Round-trip source',
          searchUrl: 'https://roundtrip.example/search?q={{key}}',
          ruleSearch: SearchRule(bookList: 'class.book', name: 'tag.a@text'),
          ruleExplore: ExploreRule(bookList: 'class.book', name: 'tag.a@text'),
          ruleBookInfo: BookInfoRule(name: 'tag.h1@text'),
          ruleToc: TocRule(chapterList: 'class.chapters'),
          ruleContent: ContentRule(content: 'id.content'),
        );
        final original = jsonEncode([source.toJson()]);
        final first = await service.parseAndPreview(original);
        expect(
          (await service.applyImportDecisions(first.items)).success,
          isTrue,
        );

        final same = (await service.parseAndPreview(original)).items.single;
        expect(same.suggestedAction, ImportAction.keep);
        expect(same.hasConflict, isFalse);
        expect(same.isSelected, isFalse);

        final updated = source.copyWith(
          ruleExplore: ExploreRule(bookList: 'class.featured'),
        );
        final preview = (await service.parseAndPreview(
          jsonEncode(updated.toJson()),
        )).items.single;
        expect(preview.suggestedAction, ImportAction.update);
        expect(preview.conflicts.single, contains('发现规则'));
        expect(preview.isSelected, isTrue);
      },
    );

    test('a newer local write wins over a pending add or update', () async {
      final repository = BookSourceRepository(databaseService: databaseService);
      final original = BookSource(
        bookSourceUrl: 'https://existing.example',
        bookSourceName: 'Original',
      );
      final incoming = BookSource(
        bookSourceUrl: 'https://incoming.example',
        bookSourceName: 'Incoming',
      );
      final update = original.copyWith(bookSourceName: 'Update');
      await repository.insertOrUpdateBookSource(original);
      final preview = await service.parseAndPreview(
        jsonEncode([update.toJson(), incoming.toJson()]),
      );
      await repository.insertOrUpdateBookSources([
        original.copyWith(bookSourceName: 'Local edit'),
        incoming.copyWith(bookSourceName: 'Local insertion'),
      ]);
      final result = await service.applyImportDecisions(preview.items);
      expect(result.writtenSourceUrls, isEmpty);
      expect(result.failedCount, 2);
      expect(
        (await repository.getAllBookSources()).map((source) => source.bookSourceName),
        unorderedEquals(['Local edit', 'Local insertion']),
      );
      final freshPreview = await service.parseAndPreview(jsonEncode(update.toJson()));
      final retry = await service.applyImportDecisions(freshPreview.items);
      expect(retry.writtenSourceUrls, {original.bookSourceUrl});
      expect(retry.updatedCount, 1);
    });

    test(
      'both JSON exports round-trip boolean flags and search/discovery rules',
      () async {
        final source = BookSource(
          bookSourceUrl: 'https://export.example',
          bookSourceName: 'Export source',
          enabled: false,
          enabledExplore: true,
          enabledCookieJar: false,
          ruleSearch: SearchRule(name: 'tag.a@text'),
          ruleExplore: ExploreRule(name: 'tag.h2@text'),
        );
        for (final wrapped in [false, true]) {
          final text = service.formatAsJson([source], wrapped);
          final decoded = jsonDecode(text);
          final row = (wrapped ? decoded['sources'] : decoded).single;
          expect(row['enabled'], isFalse);
          expect(row['enabledExplore'], isTrue);
          expect(row['enabledCookieJar'], isFalse);
          final parsed = (await service.parseAndPreview(
            text,
          )).items.single.source;
          expect(parsed.enabled, isFalse);
          expect(parsed.enabledExplore, isTrue);
          expect(parsed.enabledCookieJar, isFalse);
          expect(parsed.ruleSearch?.name, 'tag.a@text');
          expect(parsed.ruleExplore?.name, 'tag.h2@text');
        }
      },
    );
  });

  group('normalizeImportFileReadError', () {
    test('returns tailored macOS sandbox guidance for permission errors', () {
      final error = FileSystemException(
        'Operation not permitted',
        '/tmp/legado_all_booksources.json',
        const OSError('Operation not permitted', 1),
      );

      final message = normalizeImportFileReadError(
        error,
        filePath: '/tmp/legado_all_booksources.json',
        isMacOS: true,
      );

      expect(message, contains('macOS 沙盒'));
      expect(message, contains('选择文件'));
      expect(message, contains('应用文稿目录'));
    });

    test(
      'falls back to the original exception message for ordinary errors',
      () {
        final message = normalizeImportFileReadError(
          Exception('文件不存在: /tmp/missing.json'),
          filePath: '/tmp/missing.json',
        );

        expect(message, '文件不存在: /tmp/missing.json');
      },
    );
  });
}
