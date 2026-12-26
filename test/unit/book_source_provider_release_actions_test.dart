import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late BookSourceProvider provider;
  final dbService = DatabaseService.instance;
  late _RecordingBookSourceImportExportService importExportService;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 3,
      onCreate: (db, version) async {
        await db.execute('''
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
        ''');
      },
    );
    await dbService.setTestDatabase(testDb);
    importExportService = _RecordingBookSourceImportExportService(
      databaseService: dbService,
    );
    provider = BookSourceProvider.forTest(dbService, importExportService);
  });

  tearDown(() async {
    provider.dispose();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('书源新增、启用禁用、编辑保存、删除均写入数据库', () async {
    final source = BookSource(
      bookSourceUrl: 'https://release-source.example',
      bookSourceName: '发布测试源',
      bookSourceGroup: '发布测试',
      enabled: true,
      searchUrl: 'https://release-source.example/search,{\$key}',
      ruleSearch: SearchRule(
        bookList: 'body',
        name: 'h1',
        author: '.author',
        bookUrl: 'a@href',
      ),
      ruleBookInfo: BookInfoRule(name: 'h1', tocUrl: 'a@href'),
      ruleToc: TocRule(
        chapterList: 'a',
        chapterName: 'text',
        chapterUrl: 'href',
      ),
      ruleContent: ContentRule(content: '.content'),
    );

    await provider.addSource(source);
    expect(provider.sources, hasLength(1));
    expect(
      (await dbService.getAllBookSources()).single.bookSourceName,
      '发布测试源',
    );

    await provider.toggleSourceEnabled(source.bookSourceUrl);
    expect(provider.sources.single.enabled, isFalse);
    expect((await dbService.getAllBookSources()).single.enabled, isFalse);

    await provider.updateSource(
      source.copyWith(bookSourceName: '发布测试源-已编辑', enabled: true),
    );
    expect(provider.sources.single.bookSourceName, '发布测试源-已编辑');
    expect(
      (await dbService.getAllBookSources()).single.bookSourceName,
      '发布测试源-已编辑',
    );

    await provider.removeSource(source.bookSourceUrl);
    expect(provider.sources, isEmpty);
    expect(await dbService.getAllBookSources(), isEmpty);
  });

  test('分组列表跟随增删、改组与数据库重载更新，合并大小写不同的名称', () async {
    final source = BookSource(
      bookSourceUrl: 'https://groups.example',
      bookSourceName: '多分组',
      bookSourceGroup: 'Alpha，alpha, Beta',
    );
    expect(provider.getAllGroups(), isEmpty);
    await provider.addSources([source]);
    expect(provider.getAllGroups(), ['Alpha', 'Beta']);
    expect(provider.getSourcesByGroup('   '), isEmpty);
    await provider.updateSource(source.copyWith(bookSourceGroup: 'Gamma'));
    expect(provider.getAllGroups(), ['Gamma']);
    await dbService.updateBookSource(source);
    await provider.loadSources();
    expect(provider.getAllGroups(), ['Alpha', 'Beta']);
    await provider.removeSource(source.bookSourceUrl);
    expect(provider.getAllGroups(), isEmpty);
    await provider.addSource(source);
    expect(provider.getAllGroups(), ['Alpha', 'Beta']);
  });

  test('空白分组查询只返回未分组书源', () async {
    await provider.addSources([
      BookSource(bookSourceUrl: 'https://one.example', bookSourceName: '未分组'),
      BookSource(
        bookSourceUrl: 'https://two.example',
        bookSourceName: '有分组',
        bookSourceGroup: '推荐',
      ),
    ]);
    expect(provider.getSourcesByGroup('  ').single.bookSourceName, '未分组');
  });

  test('批量启用、批量禁用和批量删除路径有效', () async {
    await provider.addSources([
      BookSource(
        bookSourceUrl: 'https://release-a.example',
        bookSourceName: '发布源 A',
        enabled: true,
      ),
      BookSource(
        bookSourceUrl: 'https://release-b.example',
        bookSourceName: '发布源 B',
        enabled: false,
      ),
    ]);

    await provider.disableAllSources();
    expect(provider.sources.every((source) => !source.enabled), isTrue);
    expect(
      (await dbService.getAllBookSources()).every((source) => !source.enabled),
      isTrue,
    );

    await provider.enableAllSources();
    expect(provider.sources.every((source) => source.enabled), isTrue);
    expect(
      (await dbService.getAllBookSources()).every((source) => source.enabled),
      isTrue,
    );

    await provider.deleteAllSources();
    expect(provider.sources, isEmpty);
    expect(await dbService.getAllBookSources(), isEmpty);
  });

  test('导出可限制为选中的书源而不是总是导出全部', () async {
    final sourceA = BookSource(
      bookSourceUrl: 'https://release-export-a.example',
      bookSourceName: '导出源 A',
    );
    final sourceB = BookSource(
      bookSourceUrl: 'https://release-export-b.example',
      bookSourceName: '导出源 B',
    );
    await provider.addSources([sourceA, sourceB]);

    await provider.exportSources('json', sources: [sourceB]);

    expect(importExportService.exportedSources, hasLength(1));
    expect(
      importExportService.exportedSources.single.bookSourceUrl,
      sourceB.bookSourceUrl,
    );
    expect(importExportService.exportedFormat, ExportFormat.json);
  });
}

class _RecordingBookSourceImportExportService
    extends BookSourceImportExportService {
  _RecordingBookSourceImportExportService({required super.databaseService});

  List<BookSource> exportedSources = <BookSource>[];
  ExportFormat? exportedFormat;

  @override
  Future<ImportExportResult> exportToFile(
    List<BookSource> sources, {
    ExportFormat format = ExportFormat.json,
    String? fileName,
    ImportExportConfig? config,
    Function(String)? onProgress,
  }) async {
    exportedSources = List<BookSource>.from(sources);
    exportedFormat = format;
    return ImportExportResult(
      success: true,
      message: 'recorded',
      totalCount: sources.length,
      successCount: sources.length,
    );
  }
}
