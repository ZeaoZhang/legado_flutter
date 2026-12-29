import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/services/cache/cache_management_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final database = DatabaseService.instance;
  late TestEnvironment environment;
  late Database db;
  late File old;
  late ChapterCacheRepository reader;
  final book = Book(
    bookUrl: 'https://cleanup.example/book',
    origin: 'https://cleanup.example',
    name: '缓存书籍',
  );
  final chapter = BookChapter(
    bookUrl: book.bookUrl,
    url: '${book.bookUrl}/chapter',
    title: '缓存章',
    index: 0,
  );

  setUp(() async {
    environment = await TestEnvironment.setup(
      sharedPrefs: {
        CacheManagementService.autoCleanEnabledKey: true,
        CacheManagementService.autoClearDaysKey: 7,
      },
    );
    db = await openDatabase(inMemoryDatabasePath, version: 1);
    await database.recreateSchemaForTest(db);
    await database.setTestDatabase(db);
    reader = ChapterCacheRepository(databaseService: database);
    await reader.writeOnlineChapter(book, chapter, '旧章节正文');
    old = (await reader.findOnlineChapter(book, chapter))!;
    await old.setLastAccessed(
      DateTime.now().subtract(const Duration(days: 40)),
    );
  });

  tearDown(() async {
    await db.close();
    database.clearTestDatabase();
    await environment.tearDown();
  });

  Future<void> startup() async => CacheManagementService.cleanOnStartup(
    await SharedPreferences.getInstance(),
    database,
  );

  test('startup unlink does not delete a concurrent replacement', () async {
    final deleting = Completer<void>();
    final releaseDelete = Completer<void>();
    final staged = Completer<void>();
    final writer = ChapterCacheRepository(databaseService: database);
    final independent = chapter.copyWith(url: '${book.bookUrl}/independent');
    await IOOverrides.runWithIOOverrides(
      () async {
        final cleanup = startup();
        await deleting.future.timeout(const Duration(seconds: 3));
        final publish = writer.writeOnlineChapter(book, chapter, '刚下载的正文');
        try {
          await staged.future.timeout(const Duration(seconds: 3));
          // The replacement has reached publication, but another path need not
          // wait for the in-progress unlink.
          await writer.writeOnlineChapter(book, independent, '另一章正文');
          expect(await reader.readOnlineChapter(book, independent), '另一章正文');
        } finally {
          releaseDelete.complete();
          await Future.wait([cleanup, publish]);
        }
      },
      _InterceptFiles((file) {
        if (file.path == old.path) {
          return _InterceptedFile(
            file,
            beforeDelete: () async {
              deleting.complete();
              await releaseDelete.future;
            },
          );
        }
        if (file.path.endsWith('/body')) {
          return _InterceptedFile(
            file,
            onWrite: (contents) {
              if (contents == '刚下载的正文') Timer.run(staged.complete);
            },
          );
        }
        return file;
      }),
    );

    expect(await old.readAsString(), '刚下载的正文');
  });

  test(
    'expiry skips a local reader and preserves its queued rewrite',
    () async {
      const url = 'books/local.txt';
      final cache = ChapterCacheService(databaseService: database);
      final file = File(await cache.getChapterCacheFilePath(url, 0));
      await file.writeAsString('上次缓存的本地正文');
      await file.setLastAccessed(
        DateTime.now().subtract(const Duration(days: 40)),
      );
      final reading = Completer<void>();
      final resume = Completer<void>();
      await IOOverrides.runWithIOOverrides(
        () async {
          final read = cache.getCachedChapterContent(url, 0);
          await reading.future.timeout(const Duration(seconds: 3));
          final write = cache.writeLocalChapter(url, 0, '重新提取的本地正文');
          try {
            await startup();
            expect(await file.exists(), isTrue);
          } finally {
            resume.complete();
          }
          expect(await read, '上次缓存的本地正文');
          await write;
          expect(await file.readAsString(), '重新提取的本地正文');
        },
        _InterceptFiles(
          (entry) => entry.path == file.path
              ? _InterceptedFile(
                  entry,
                  beforeRead: () async {
                    reading.complete();
                    await resume.future;
                  },
                )
              : entry,
        ),
      );
    },
  );

  test(
    'startup cleanup skips an active reader in a different repository',
    () async {
      final reading = Completer<void>();
      final releaseRead = Completer<void>();
      await IOOverrides.runWithIOOverrides(
        () async {
          final read = reader.readOnlineChapter(book, chapter);
          await reading.future.timeout(const Duration(seconds: 3));
          try {
            await startup();
            expect(await old.exists(), isTrue);
          } finally {
            releaseRead.complete();
            expect(await read, '旧章节正文');
          }
        },
        _InterceptFiles(
          (file) => file.path == old.path
              ? _InterceptedFile(
                  file,
                  beforeRead: () async {
                    reading.complete();
                    await releaseRead.future;
                  },
                )
              : file,
        ),
      );

      // Once the read completes, a later expiration can still clean this path.
      await old.setLastAccessed(
        DateTime.now().subtract(const Duration(days: 40)),
      );
      await startup();
      expect(await old.exists(), isFalse);
    },
  );
}

final class _InterceptFiles extends IOOverrides {
  _InterceptFiles(this.wrap);

  final File Function(File) wrap;

  @override
  File createFile(String path) => wrap(super.createFile(path));
}

class _InterceptedFile implements File {
  _InterceptedFile(
    this._file, {
    this.beforeDelete,
    this.beforeRead,
    this.onWrite,
  });

  final File _file;
  final Future<void> Function()? beforeDelete;
  final Future<void> Function()? beforeRead;
  final void Function(String)? onWrite;

  @override
  String get path => _file.path;

  @override
  Directory get parent => _file.parent;

  @override
  Future<bool> exists() => _file.exists();

  @override
  Future<FileStat> stat() => _file.stat();

  @override
  Future<int> length() async => _file.lengthSync();

  @override
  Future<File> rename(String newPath) async => _file.renameSync(newPath);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    await beforeDelete?.call();
    return _file.delete(recursive: recursive);
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async {
    await beforeRead?.call();
    return _file.readAsString(encoding: encoding);
  }

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) async {
    await _file.writeAsString(
      contents,
      mode: mode,
      encoding: encoding,
      flush: flush,
    );
    onWrite?.call(contents);
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
