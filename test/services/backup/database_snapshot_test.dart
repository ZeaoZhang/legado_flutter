import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

void main() {
  final service = BackupService();
  final database = DatabaseService.instance;
  final settings = ConfigRepository(databaseService: database);
  late Directory directory;
  late String previousPath;

  setUp(() async {
    previousPath = await getDatabasesPath();
    directory = await Directory.systemTemp.createTemp('legado_snapshot_');
    await databaseFactory.setDatabasesPath(directory.path);
  });

  tearDown(() async {
    await database.close();
    await databaseFactory.setDatabasesPath(previousPath);
    await directory.delete(recursive: true);
  });

  test(
    'library-only restore preserves the destination settings table',
    () async {
      await settings.setValue('theme', 'source');
      final file = await service.createAutoBackup(directory.path);
      await settings.setValue('theme', 'receiver');
      await database.restoreSnapshot(
        file,
        localConfigKeys: const {},
        preserveTables: const {'config'},
      );
      expect(await settings.getValue('theme'), 'receiver');
    },
  );

  test(
    'successive snapshots survive writes, restore and cold reopen',
    () async {
      final folder = p.join(directory.path, "reader's backups");
      await settings.setValue('theme', 'paper');
      final first = await service.createAutoBackup(folder);
      await settings.setValue('theme', 'night');
      final second = await service.createAutoBackup(folder);
      expect(first, isNot(second));
      expect(await settings.getValue('theme'), 'night');
      await service.restoreDatabase(first);
      expect(await settings.getValue('theme'), 'paper');
      await settings.setValue('size', '18');
      await database.close();
      expect(await settings.getValue('size'), '18');
      await service.restoreDatabase(second);
      expect(await settings.getValue('theme'), 'night');
      expect(await settings.getValue('size'), isNull);
    },
  );

  test(
    'corrupt, unrelated and incompatible files leave current data usable',
    () async {
      await settings.setValue('theme', 'original');
      final unrelated = p.join(directory.path, 'unrelated.db');
      final db = await openDatabase(unrelated);
      await db.execute('CREATE TABLE other (id INTEGER)');
      await db.close();
      final corrupt = p.join(directory.path, 'broken.db');
      await File(corrupt).writeAsString('not sqlite');
      final future = await service.createAutoBackup(directory.path);
      final incompatible = await openDatabase(future);
      await incompatible.setVersion(9999);
      await incompatible.close();
      for (final path in [unrelated, corrupt, future]) {
        expect(await service.validateBackupFile(path), isFalse);
        await expectLater(service.restoreDatabase(path), throwsException);
        expect(await settings.getValue('theme'), 'original');
      }
      await settings.setValue('theme', 'changed');
      expect(await settings.getValue('theme'), 'changed');
    },
  );

  test(
    'failed restore rolls back changes already made inside the transaction',
    () async {
      await settings.setValue('theme', 'old');
      final db = await database.database;
      await db.insert('book_sources', {
        'book_source_url': 'https://old.example',
        'book_source_name': 'Old source',
      });
      final snapshot = await service.createAutoBackup(directory.path);
      await settings.setValue('theme', 'new');
      await db.update('book_sources', {'book_source_name': 'New source'});
      await db.execute(
        '''CREATE TEMP TRIGGER fail_restore BEFORE INSERT ON config
      WHEN NEW.value = 'old' BEGIN SELECT RAISE(ABORT, 'full'); END''',
      );
      final notifier = BookSourceChangeNotifier.instance;
      final revision = notifier.revision;
      await expectLater(service.restoreDatabase(snapshot), throwsException);
      expect(await settings.getValue('theme'), 'new');
      expect(notifier.revision, revision);
      expect(
        (await db.query('book_sources')).single,
        containsPair('book_source_name', 'New source'),
      );
      await db.execute('DROP TRIGGER fail_restore');
      await service.restoreDatabase(snapshot);
      expect(notifier.revision, revision + 1);
      expect(await settings.getValue('theme'), 'old');
      expect(
        (await db.query('book_sources')).single,
        containsPair('book_source_name', 'Old source'),
      );
    },
  );

  test('a failed destination never invalidates the active database', () async {
    await settings.setValue('theme', 'paper');
    final target = p.join(directory.path, 'blocked.db');
    await Directory(target).create();
    await expectLater(service.backupDatabase(target), throwsException);
    expect(await settings.getValue('theme'), 'paper');
    expect(await Directory(target).exists(), isTrue);
  });

  test(
    'restoring another device keeps this device’s backup directory',
    () async {
      await settings.setBackupPath('/previous-device');
      final snapshot = await service.createAutoBackup(directory.path);
      await settings.setBackupPath(directory.path);
      await service.restoreDatabase(snapshot);
      expect(await settings.getBackupPath(), directory.path);
    },
  );

  test('old snapshot cannot clear the device chapter cache fence', () async {
    final env = await TestEnvironment.setup();
    addTearDown(env.tearDown);
    final book = Book(
      bookUrl: 'https://example.org/legacy-cache',
      origin: 'https://example.org',
      name: '缓存隔离',
    );
    final chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: '${book.bookUrl}/chapter',
      title: '章节',
      index: 0,
    );
    await BookRepository(databaseService: database).insertOrUpdateBook(book);
    await ChapterRepository(databaseService: database).insertOrUpdateChapter(chapter);
    final cache = ChapterCacheRepository(databaseService: database);
    final cacheDir = await cache.getBookCacheDirectory(book.bookUrl);
    await File('${cacheDir.path}/chapter_0.txt').writeAsString('旧来源的正文');
    await settings.setValue('theme', 'backup');
    final snapshot = await service.createAutoBackup(directory.path);
    final legacy = await openDatabase(snapshot);
    await legacy.execute('DROP TABLE chapter_cache_source_changes');
    await legacy.execute('DROP TABLE legacy_chapter_cache_identity');
    await legacy.close();

    final live = await database.database;
    await live.insert('chapter_cache_source_changes', {'book_url': book.bookUrl});
    await settings.setValue('theme', 'receiver');
    await service.restoreDatabase(snapshot);

    expect(await settings.getValue('theme'), 'backup');
    expect(await cache.readOnlineChapter(book, chapter), isNull);
  });

  test('a database missing a table cannot replace any live data', () async {
    await settings.setValue('theme', 'old');
    final snapshot = await service.createAutoBackup(directory.path);
    final db = await openDatabase(snapshot);
    await db.execute('DROP TABLE reading_progress');
    await db.close();
    await settings.setValue('theme', 'new');
    expect(await service.validateBackupFile(snapshot), isFalse);
    await expectLater(service.restoreDatabase(snapshot), throwsException);
    expect(await settings.getValue('theme'), 'new');
  });

  test(
    'auto backup works without a configured folder and avoids duplicate runs',
    () async {
      final env = await TestEnvironment.setup();
      addTearDown(env.tearDown);
      await settings.setAutoBackup(true);
      await Future.wait([
        service.performAutoBackup(),
        service.performAutoBackup(),
      ]);
      final files = await service.getBackupFiles(
        p.join(env.docsDir.path, 'backups'),
      );
      expect(files, hasLength(1));
      expect(await service.validateBackupFile(files.single.path), isTrue);
      expect(await service.shouldAutoBackup(), isFalse);
    },
  );

  test(
    'imported settings cannot redirect future backup writes or expose WebDAV credentials',
    () async {
      await settings.setBackupPath(directory.path);
      await settings.setValue(ConfigRepository.keyWebDavConfig, 'private');
      final data = await service.exportAllDataToJson();
      expect(
        data['configs'],
        isNot(contains(ConfigRepository.keyWebDavConfig)),
      );
      expect(data['configs'], isNot(contains(ConfigRepository.keyBackupPath)));
      await service.importAllDataFromJson({
        'version': 1,
        'configs': {ConfigRepository.keyBackupPath: '/other', 'theme': 'paper'},
      });
      expect(await settings.getBackupPath(), directory.path);
      expect(await settings.getValue('theme'), 'paper');
    },
  );

  test('invalid JSON input cannot start a partial restore', () async {
    final file = File(p.join(directory.path, 'incomplete.json'));
    for (final text in [
      '{"version":1}',
      '{"version":2,"books":[]}',
      '{"version":1,"books":[],"configs":42}',
    ]) {
      await file.writeAsString(text);
      expect(await service.validateBackupFile(file.path), isFalse);
      await expectLater(service.importFromJsonFile(file.path), throwsException);
    }
  });

  test(
    'same-version legacy snapshot restores without changing the file',
    () async {
      final live = await database.database;
      await live.insert('books', {
        'book_url': 'legacy',
        'name': 'Legacy',
        'author': 'Writer',
      });
      final snapshot = await service.createAutoBackup(directory.path);
      final legacy = await openDatabase(snapshot);
      await legacy.execute('ALTER TABLE books DROP COLUMN toc_rule');
      await legacy.execute('DROP TABLE dict_query_history');
      await legacy.execute('''CREATE TRIGGER incoming_only AFTER INSERT ON books
      BEGIN SELECT RAISE(ABORT, 'must not run on the receiver'); END''');
      await legacy.close();
      final before = await File(snapshot).readAsBytes();
      await live.delete('books');

      expect(await service.validateBackupFile(snapshot), isTrue);
      await service.restoreDatabase(snapshot);
      final books = (await service.exportAllDataToJson())['books'] as List;
      expect(books.single, containsPair('name', 'Legacy'));
      expect(books.single, containsPair('toc_rule', null));
      expect(await File(snapshot).readAsBytes(), before);
      await live.insert('books', {'book_url': 'receiver-only'});
    },
  );

  test(
    'v1.0.0 restore keeps reading data and refreshes discovery sources',
    () async {
      final snapshot = p.join(directory.path, 'release-1.0.0.db');
      final schema = await File(
        'test/services/backup/fixtures/v1_0_0_schema.sql',
      ).readAsString();
      final legacy = await openDatabase(snapshot);
      try {
        final batch = legacy.batch();
        for (final sql
            in schema.split(';').where((sql) => sql.trim().isNotEmpty)) {
          batch.execute(sql);
        }
        batch.insert('books', {
          'book_url': 'legacy-book',
          'name': 'Legacy novel',
          'origin': 'https://legacy.example',
          'dur_chapter_pos': 120,
        });
        batch.insert('reading_progress', {
          'book_url': 'legacy-book',
          'chapter_index': 9,
          'character_index': 120,
        });
        batch.insert('bookmarks', {
          'time': 17,
          'book_name': 'Legacy novel',
          'content': 'Saved mark',
        });
        batch.insert('text_annotations', {
          'id': 23,
          'book_url': 'legacy-book',
          'chapter_index': 9,
          'start_offset': 120,
          'end_offset': 140,
          'note': 'Saved note',
          'create_time': 20,
          'update_time': 22,
        });
        batch.insert('book_sources', {
          'book_source_url': 'https://legacy.example',
          'book_source_name': 'Legacy source',
          'explore_url': 'https://legacy.example/explore',
        });
        batch.insert('dict_rules', {
          'name': 'Legacy dictionary',
          'url': 'https://dict.example/{{key}}',
        });
        await batch.commit(noResult: true);
      } finally {
        await legacy.close();
      }
      final before = await File(snapshot).readAsBytes();
      final live = await database.database;
      await live.insert('book_sources', {
        'book_source_url': 'https://old.example',
        'book_source_name': 'Old source',
      });
      await live.insert('dict_query_history', {
        'word': 'local',
        'query_time': 1,
      });
      final notifier = BookSourceChangeNotifier.instance;
      final revision = notifier.revision;

      expect(await service.validateBackupFile(snapshot), isTrue);
      expect(notifier.revision, revision);
      await service.restoreDatabase(snapshot);
      expect(notifier.revision, revision + 1);
      expect(
        (await live.query('books')).single,
        containsPair('dur_chapter_pos', 120),
      );
      expect(
        (await live.query('reading_progress')).single,
        containsPair('chapter_index', 9),
      );
      expect(
        (await live.query('bookmarks')).single,
        containsPair('content', 'Saved mark'),
      );
      expect(
        (await live.query('text_annotations')).single,
        containsPair('note', 'Saved note'),
      );
      expect(
        (await live.query('book_sources')).single,
        containsPair('explore_url', 'https://legacy.example/explore'),
      );
      expect(
        (await live.query('dict_rules')).single,
        containsPair('url_rule', 'https://dict.example/{{key}}'),
      );
      expect(await live.query('dict_query_history'), isEmpty);
      expect(await File(snapshot).readAsBytes(), before);
    },
  );

  test(
    'unknown same-version tables and columns are rejected without writes',
    () async {
      await settings.setValue('theme', 'backup');
      final snapshot = await service.createAutoBackup(directory.path);
      await settings.setValue('theme', 'receiver');
      final notifier = BookSourceChangeNotifier.instance;
      final revision = notifier.revision;
      for (final (undo, change) in [
        ('', 'CREATE TABLE foreign_data (id INTEGER PRIMARY KEY)'),
        (
          'DROP TABLE foreign_data',
          'ALTER TABLE books ADD COLUMN foreign_data TEXT',
        ),
      ]) {
        final db = await openDatabase(snapshot);
        try {
          if (undo.isNotEmpty) await db.execute(undo);
          await db.execute(change);
        } finally {
          await db.close();
        }
        expect(await service.validateBackupFile(snapshot), isFalse);
        await expectLater(
          service.restoreDatabase(snapshot),
          throwsFormatException,
        );
        expect(await settings.getValue('theme'), 'receiver');
        expect(notifier.revision, revision);
      }
    },
  );

  test('same-version snapshot missing a required column is rejected', () async {
    await settings.setValue('theme', 'original');
    final snapshot = await service.createAutoBackup(directory.path);
    final legacy = await openDatabase(snapshot);
    await legacy.execute('ALTER TABLE books DROP COLUMN charset');
    await legacy.close();
    expect(await service.validateBackupFile(snapshot), isFalse);
    await expectLater(service.restoreDatabase(snapshot), throwsException);
    expect(await settings.getValue('theme'), 'original');
  });

  test('late invalid JSON row rejects the whole backup before writes', () async {
    final file = File(p.join(directory.path, 'bad-row.json'));
    for (final lateSection in [
      '"rss_sources":[{"source_url":"https://example.org"},{"source_url":42}]',
      '"book_sources":[{"bookSourceUrl":"https://example.org","ruleToc":42}]',
    ]) {
      await file.writeAsString('''{"version":1,
        "books":[{"book_url":"new","name":"New"}],
        $lateSection}''');
      expect(await service.validateBackupFile(file.path), isFalse);
      await expectLater(service.importFromJsonFile(file.path), throwsException);
      final data = await service.exportAllDataToJson();
      expect(data['books'], isEmpty);
      expect(data['rss_sources'], isEmpty);
      expect(data['book_sources'], isEmpty);
    }
  });

  test('JSON merge rolls back earlier writes on a late SQL error', () async {
    await settings.setValue('theme', 'original');
    final db = await database.database;
    await db.execute('''CREATE TEMP TRIGGER fail_json BEFORE INSERT ON config
      WHEN NEW.value = 'blocked' BEGIN SELECT RAISE(ABORT, 'full'); END''');
    final backup = {
      'version': 1,
      'books': [
        {
          'book_url': 'new',
          'name': 'New',
          'author': 'Writer',
          'toc_url': '',
          'origin': 'local',
          'origin_name': '',
        },
      ],
      'book_groups': [
        {'group_id': 72, 'group_name': 'Imported'},
      ],
      'book_sources': [
        {
          'bookSourceUrl': 'https://books.example',
          'bookSourceName': 'Books',
          'ruleToc': {'chapterList': '.chapter'},
        },
      ],
      'rss_sources': [
        {'source_url': 'https://rss.example', 'enabled': false},
      ],
      'configs': {'theme': 'paper', 'font': 'blocked'},
    };
    await expectLater(
      service.importAllDataFromJson(backup),
      throwsA(predicate((Object e) => e.toString().contains('full'))),
    );
    final afterFailure = await service.exportAllDataToJson();
    for (final key in ['books', 'book_groups', 'book_sources', 'rss_sources']) {
      expect(afterFailure[key], isEmpty, reason: '$key was partially imported');
    }
    expect(await settings.getValue('theme'), 'original');
    expect(await settings.getValue('font'), isNull);

    await db.execute('DROP TRIGGER fail_json');
    await service.importAllDataFromJson(backup);
    final afterSuccess = await service.exportAllDataToJson();
    expect((afterSuccess['books'] as List).single, containsPair('name', 'New'));
    expect(
      (afterSuccess['book_groups'] as List).single,
      containsPair('group_name', 'Imported'),
    );
    expect(
      (afterSuccess['book_sources'] as List).single,
      containsPair('ruleToc', containsPair('chapterList', '.chapter')),
    );
    expect(
      (afterSuccess['rss_sources'] as List).single,
      containsPair('enabled', 0),
    );
    expect(await settings.getValue('theme'), 'paper');
  });

  test(
    'automatic backups respect interval and retain only managed snapshots',
    () async {
      final folder = await directory.createTemp('auto');
      final userFile = await File(
        p.join(folder.path, 'user.db'),
      ).writeAsString('mine');
      await settings.setAutoBackup(true);
      await settings.setBackupPath(folder.path);
      await settings.setInt('max_backup_count', 3);
      await settings.setInt('auto_backup_interval', 6);
      await settings.setLastBackupTime(
        DateTime.now()
            .subtract(const Duration(hours: 7))
            .millisecondsSinceEpoch,
      );
      expect(await service.shouldAutoBackup(), isTrue);
      for (var i = 0; i < 4; i++) {
        await settings.setLastBackupTime(0);
        await service.performAutoBackup();
      }
      expect(await service.shouldAutoBackup(), isFalse);
      expect(await userFile.readAsString(), 'mine');
      expect(
        (await service.getBackupFiles(
          folder.path,
        )).where((f) => f.path != userFile.path),
        hasLength(3),
      );
    },
  );
}
