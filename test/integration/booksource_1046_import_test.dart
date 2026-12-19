@Tags(['external'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

void main() {
  if (_shouldSkipOnCi) return;

  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late DatabaseService dbService;
  late BookSourceRepository repository;
  late BookSourceImportExportService importService;

  setUp(() async {
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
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

    dbService = DatabaseService.instance;
    await dbService.setTestDatabase(testDb);
    repository = BookSourceRepository(databaseService: dbService);
    importService = BookSourceImportExportService(databaseService: dbService);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  group('BookSource 1046 导入集成测试', () {
    test('导入 example/booksource_1046.json 应全部成功入库', () async {
      final sourceFile = _resolveSourceFilePath();
      final content = await File(sourceFile).readAsString();
      final decoded = jsonDecode(content) as List<dynamic>;
      final expectedTotal = decoded.length;
      final expectedUniqueUrls = decoded
          .whereType<Map<dynamic, dynamic>>()
          .map((item) => (item['bookSourceUrl'] ?? '').toString().trim())
          .where((url) => url.isNotEmpty)
          .toSet()
          .length;

      final result = await importService.importFromContent(
        content,
        const ImportExportConfig(
          validateSources: true,
          overwriteExisting: true,
          enableDebugLog: false,
        ),
        null,
      );

      final sourcesInDb = await repository.getAllBookSources();

      expect(result.success, isTrue);
      expect(result.totalCount, expectedTotal);
      expect(result.successCount, expectedTotal);
      expect(result.failedCount, 0);
      expect(sourcesInDb.length, expectedUniqueUrls);
    });

    test('规则校验问题应作为提示而非阻断导入', () async {
      const content = '''
[
  {
    "bookSourceUrl": "https://invalid-rule.example.com",
    "bookSourceName": "规则提示书源",
    "searchUrl": "\${key}",
    "ruleSearch": {
      "bookList": ".list",
      "name": ".name"
    }
  }
]
''';

      final result = await importService.importFromContent(
        content,
        const ImportExportConfig(
          validateSources: true,
          overwriteExisting: true,
          enableDebugLog: false,
        ),
        null,
      );

      expect(result.success, isTrue);
      expect(result.totalCount, 1);
      expect(result.successCount, 1);
      expect(result.failedCount, 0);
      expect(result.warnings.any((w) => w.contains('规则校验提示')), isTrue);
    });
  });
}

String _resolveSourceFilePath() {
  final currentDir = Directory.current.path;
  final candidates = <String>[
    p.normalize(p.join(currentDir, 'sources', 'booksource_1046.json')),
    p.normalize(p.join(currentDir, '..', 'sources', 'booksource_1046.json')),
    p.normalize(p.join(currentDir, '..', 'example', 'booksource_1046.json')),
    p.normalize(
      p.join(currentDir, 'legado_ios', '..', 'example', 'booksource_1046.json'),
    ),
    p.normalize(p.join(currentDir, 'example', 'booksource_1046.json')),
  ];

  // 从 git worktree 解析主仓库根目录，补充主仓库 sources/ 候选
  final mainRepoRoot = _findMainRepoRoot();
  if (mainRepoRoot != null) {
    candidates.add(
      p.normalize(p.join(mainRepoRoot, 'sources', 'booksource_1046.json')),
    );
  }

  for (final filePath in candidates) {
    if (File(filePath).existsSync()) {
      return filePath;
    }
  }

  throw StateError(
    '未找到 booksource_1046.json，请检查测试运行目录（已尝试 sources/ 与 example/ 路径）',
  );
}

String? _findMainRepoRoot() {
  final gitFile = File(p.join(Directory.current.path, '.git'));
  if (!gitFile.existsSync()) return null;
  final content = gitFile.readAsStringSync().trim();
  if (!content.startsWith('gitdir: ')) return null;
  final gitDir = content.substring(7).trim();
  return p.dirname(p.dirname(p.dirname(gitDir)));
}

bool get _shouldSkipOnCi =>
    Platform.environment['CI'] == 'true' ||
    Platform.environment['GITHUB_ACTIONS'] == 'true';
