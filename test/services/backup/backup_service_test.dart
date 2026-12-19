import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

void main() {
  late Database testDb;
  late Directory tempDir;
  late BackupService backupService;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
    tempDir = await Directory.systemTemp.createTemp('backup_service_test_');
    backupService = BackupService();
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'books backup imports valid entries and skips invalid entries',
    () async {
      final repository = BookRepository(databaseService: dbService);
      final book = _book('local://backup-valid');
      final group = const BookGroup(groupId: 7, groupName: '备份分组');

      await backupService.importBooks(<String, dynamic>{
        'books': <Map<String, dynamic>>[
          book.toJson(),
          <String, dynamic>{'book_url': 42, 'name': '坏数据'},
        ],
        'book_groups': <Map<String, dynamic>>[
          group.toJson(),
          <String, dynamic>{'group_id': 'bad', 'group_name': '坏分组'},
        ],
      });

      final restoredBook = await repository.getBookByUrl(book.bookUrl);
      final restoredGroup = await repository.getGroupById(group.groupId);

      expect(restoredBook?.name, '备份测试书');
      expect(restoredBook?.author, '备份作者');
      expect(restoredGroup?.groupName, '备份分组');
      expect(await repository.getAllBooks(), hasLength(1));
      expect(
        (await repository.getAllGroups()).where((item) => item.groupId == 7),
        hasLength(1),
      );

      final exported = await backupService.exportBooks();
      expect(exported['version'], 1);
      expect(exported['books'], isA<List<dynamic>>());
      expect(exported['book_groups'], isA<List<dynamic>>());
      expect(exported['books'], hasLength(1));
      expect(exported['books'][0]['book_url'], book.bookUrl);
    },
  );

  test('JSON backup file info and validation read exported metadata', () async {
    final repository = BookRepository(databaseService: dbService);
    await repository.insertOrUpdateBook(_book('local://backup-file'));

    final filePath = path.join(tempDir.path, 'backup.json');
    final exportedPath = await backupService.exportToJsonFile(filePath);

    expect(exportedPath, filePath);
    expect(await backupService.validateBackupFile(filePath), isTrue);

    final info = await backupService.getBackupInfo(filePath);
    expect(info['name'], 'backup.json');
    expect(info['type'], 'json');
    expect(info['version'], 1);
    expect(info['export_time'], isA<int>());

    final decoded =
        jsonDecode(await File(filePath).readAsString()) as Map<String, dynamic>;
    expect(decoded['books'], isA<List<dynamic>>());
    expect(decoded['books'][0]['book_url'], 'local://backup-file');
  });

  test(
    'backup file listing ignores unrelated files and cleans older backups',
    () async {
      final oldDb = File(path.join(tempDir.path, 'old.db'));
      final middleJson = File(path.join(tempDir.path, 'middle.json'));
      final newestJson = File(path.join(tempDir.path, 'newest.json'));
      final ignoredTxt = File(path.join(tempDir.path, 'ignored.txt'));

      await oldDb.writeAsString('db');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await middleJson.writeAsString('{"version":1}');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await newestJson.writeAsString('{"version":1}');
      await ignoredTxt.writeAsString('ignore');

      final files = await backupService.getBackupFiles(tempDir.path);
      expect(files.map((file) => path.basename(file.path)), <String>[
        'newest.json',
        'middle.json',
        'old.db',
      ]);

      final deleted = await backupService.cleanOldBackups(
        tempDir.path,
        keepCount: 2,
      );

      expect(deleted, 1);
      expect(await newestJson.exists(), isTrue);
      expect(await middleJson.exists(), isTrue);
      expect(await oldDb.exists(), isFalse);
      expect(await ignoredTxt.exists(), isTrue);
    },
  );
}

Book _book(String url) {
  return Book(
    bookUrl: url,
    name: '备份测试书',
    author: '备份作者',
    origin: 'local',
    originName: '本地',
    group: 7,
    totalChapterNum: 3,
  );
}
