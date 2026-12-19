import 'dart:io';
import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/cache_key_utils.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import '../test_utils/test_path_provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;
  late Directory tempDir;
  late Directory docsDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('legado_cache_export_');
    docsDir = Directory('${tempDir.path}/docs');
    await docsDir.create(recursive: true);
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: tempDir,
      applicationDocumentsDirectory: docsDir,
    );
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  // ---- Issue 1: _safeExportName filename portability ----

  test('_safeExportName replaces Windows-illegal characters', () {
    expect(
      CacheProvider.safeExportNameForTest('<BAD>:file"name|here?*'),
      '_BAD__file_name_here__',
    );
  });

  test('_safeExportName trims terminal dots and spaces', () {
    expect(
      CacheProvider.safeExportNameForTest('  leading'),
      'leading',
    );
    expect(
      CacheProvider.safeExportNameForTest('trailing... '),
      'trailing',
    );
    expect(
      CacheProvider.safeExportNameForTest(' .dots. '),
      'dots',
    );
  });

  test('_safeExportName neutralizes reserved Windows device basenames', () {
    expect(CacheProvider.safeExportNameForTest('CON'), '_CON');
    expect(CacheProvider.safeExportNameForTest('con'), '_con');
    expect(CacheProvider.safeExportNameForTest('PRN'), '_PRN');
    expect(CacheProvider.safeExportNameForTest('AUX'), '_AUX');
    expect(CacheProvider.safeExportNameForTest('NUL'), '_NUL');
    expect(CacheProvider.safeExportNameForTest('COM1'), '_COM1');
    expect(CacheProvider.safeExportNameForTest('COM9'), '_COM9');
    expect(CacheProvider.safeExportNameForTest('LPT1'), '_LPT1');
    expect(CacheProvider.safeExportNameForTest('LPT9'), '_LPT9');
  });

  test('_safeExportName neutralizes reserved stems before first dot', () {
    expect(CacheProvider.safeExportNameForTest('NUL.txt'), '_NUL.txt');
    expect(CacheProvider.safeExportNameForTest('CON.tar.gz'), '_CON.tar.gz');
    expect(CacheProvider.safeExportNameForTest('COM1.log'), '_COM1.log');
    expect(CacheProvider.safeExportNameForTest('LPT1.json'), '_LPT1.json');
    expect(CacheProvider.safeExportNameForTest('con.txt'), '_con.txt');
    expect(CacheProvider.safeExportNameForTest('myfile.txt'), 'myfile.txt');
  });

  test('_safeExportName returns "cache" for empty/blank input', () {
    expect(CacheProvider.safeExportNameForTest(''), 'cache');
    expect(CacheProvider.safeExportNameForTest('   '), 'cache');
    expect(CacheProvider.safeExportNameForTest('...'), 'cache');
  });

  // ---- Issue 2: Error cleared on successful export ----

  test('exportBookCache clears stale _error on success', () async {
    final book = Book(
      bookUrl: 'http://example.com/error-clear-book',
      name: 'Error Clear Book',
      author: 'Author',
      coverUrl: '',
    );

    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
    final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
    await Directory(cacheDirPath).create(recursive: true);
    await File('$cacheDirPath/chapter_0.txt')
        .writeAsString('Content for error-clear test');

    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();

    final badResult = await provider.exportBookCache(
      Book(bookUrl: 'nonexistent', name: 'Ghost', author: '', coverUrl: ''),
    );
    expect(badResult, isNull);
    expect(provider.error, '导出缓存失败');

    final goodResult = await provider.exportBookCache(book);
    expect(goodResult, isNotNull);
    expect(provider.error, isNull);
    expect(await goodResult!.exists(), isTrue);

    await goodResult.delete();
  });

  test('exportAllBookCaches clears stale _error on success', () async {
    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();

    final badResult = await provider.exportAllBookCaches();
    expect(badResult, isNull);
    expect(provider.error, '没有可导出的缓存');

    final book = Book(
      bookUrl: 'http://example.com/all-error-clear',
      name: 'All Error Clear',
      author: 'Author',
      coverUrl: '',
    );
    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
    final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
    await Directory(cacheDirPath).create(recursive: true);
    await File('$cacheDirPath/chapter_0.txt')
        .writeAsString('Content for all error clear');
    final bookRepo = BookRepository(databaseService: dbService);
    await bookRepo.insertOrUpdateBook(book);
    await provider.refresh();

    final goodResult = await provider.exportAllBookCaches();
    expect(goodResult, isNotNull);
    expect(provider.error, isNull);
    expect(await goodResult!.exists(), isTrue);

    await goodResult.delete();
  });

  // ---- Issue 3: ZIP content verification + false-success prevention ----

  test('exportBookCache ZIP contains chapter entry with expected content', () async {
    final book = Book(
      bookUrl: 'http://example.com/zip-content-book',
      name: 'ZIP Content Book',
      author: 'Test Author',
      coverUrl: '',
    );

    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
    final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
    await Directory(cacheDirPath).create(recursive: true);
    const chapterContent = 'Chapter 0 content for ZIP content test';
    await File('$cacheDirPath/chapter_0.txt').writeAsString(chapterContent);

    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();

    final exportedFile = await provider.exportBookCache(book);
    expect(exportedFile, isNotNull);

    final zipBytes = await exportedFile!.readAsBytes();
    final archive = ZipDecoder().decodeBytes(zipBytes);

    expect(archive.length, greaterThanOrEqualTo(2));

    final chapterEntry = archive.firstWhere(
      (e) => e.name.endsWith('chapter_0.txt'),
      orElse: () => throw StateError('chapter_0.txt not found in ZIP'),
    );
    final entryContent = utf8.decode(chapterEntry.content as List<int>);
    expect(entryContent, chapterContent);

    expect(
      archive.any((e) => RegExp(r'metadata_\d+\.json$').hasMatch(e.name)),
      isTrue,
    );

    await exportedFile.delete();
  });

  test(
    'exportAllBookCaches ZIP contains book subdirectory with expected content',
    () async {
      final book = Book(
        bookUrl: 'http://example.com/all-zip-content',
        name: 'All ZIP Content',
        author: 'Author',
        coverUrl: '',
      );

      final appDir = await getApplicationDocumentsDirectory();
      final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
      final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
      await Directory(cacheDirPath).create(recursive: true);
      const bulkContent = 'Content for bulk ZIP test';
      await File('$cacheDirPath/chapter_0.txt').writeAsString(bulkContent);
      final bookRepo = BookRepository(databaseService: dbService);
      await bookRepo.insertOrUpdateBook(book);

      final provider = CacheProvider(databaseService: dbService);
      await provider.initialize();
      await provider.refresh();

      final exportedFile = await provider.exportAllBookCaches();
      expect(exportedFile, isNotNull);

      final zipBytes = await exportedFile!.readAsBytes();
      final archive = ZipDecoder().decodeBytes(zipBytes);

      expect(archive.length, greaterThanOrEqualTo(2));

      // Find chapter_0.txt inside a per-book subdirectory and assert content.
      final chapterEntry = archive.firstWhere(
        (e) =>
            e.name.endsWith('chapter_0.txt') && e.name.contains('/'),
        orElse: () =>
            throw StateError('chapter_0.txt in subdirectory not found in ZIP'),
      );
      final entryContent = utf8.decode(chapterEntry.content as List<int>);
      expect(entryContent, bulkContent);

      await exportedFile.delete();
    },
  );

  // ---- Issue 3b: stale-cache false-success ----

  test('exportAllBookCaches returns null when cache dir removed after refresh',
      () async {
    final book = Book(
      bookUrl: 'http://example.com/stale-cache',
      name: 'Stale Cache',
      author: 'Author',
      coverUrl: '',
    );

    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
    final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
    await Directory(cacheDirPath).create(recursive: true);
    await File('$cacheDirPath/chapter_0.txt')
        .writeAsString('Will be removed');

    final bookRepo = BookRepository(databaseService: dbService);
    await bookRepo.insertOrUpdateBook(book);

    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();
    await provider.refresh();

    // Simulate stale cache: remove the directory after refresh.
    await Directory(cacheDirPath).delete(recursive: true);

    final exportedFile = await provider.exportAllBookCaches();
    expect(exportedFile, isNull);
    expect(provider.error, isNotNull);
  });

  // ---- Fake-success: non-txt files without chapter cache ----

  test('exportBookCache returns null when dir has non-txt files but no cache',
      () async {
    final book = Book(
      bookUrl: 'http://example.com/non-txt-book',
      name: 'Non TXT Book',
      author: 'Author',
      coverUrl: '',
    );

    final appDir = await getApplicationDocumentsDirectory();
    final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
    final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
    await Directory(cacheDirPath).create(recursive: true);
    // Write a non-.txt file — dir is non-empty but has no chapter cache.
    await File('$cacheDirPath/metadata.json').writeAsString('{}');

    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();

    final exportedFile = await provider.exportBookCache(book);
    expect(exportedFile, isNull);
    expect(provider.error, isNotNull);
  });

  test(
    'exportAllBookCaches returns null when book dir has non-txt but no cache',
    () async {
      final book = Book(
        bookUrl: 'http://example.com/bulk-non-txt',
        name: 'Bulk Non TXT',
        author: 'Author',
        coverUrl: '',
      );

      final appDir = await getApplicationDocumentsDirectory();
      final safeBookId = CacheKeyUtils.generateBookCacheKey(book.bookUrl);
      final cacheDirPath = '${appDir.path}/cache/chapters/$safeBookId';
      await Directory(cacheDirPath).create(recursive: true);
      await File('$cacheDirPath/notes.txt.not').writeAsString('not a cache');

      final bookRepo = BookRepository(databaseService: dbService);
      await bookRepo.insertOrUpdateBook(book);

      final provider = CacheProvider(databaseService: dbService);
      await provider.initialize();
      await provider.refresh();

      final exportedFile = await provider.exportAllBookCaches();
      expect(exportedFile, isNull);
      expect(provider.error, isNotNull);
    },
  );

  // ---- Preserved original tests ----

  test('exportAllBookCaches returns null and sets error when no cache', () async {
    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();

    final exportedFile = await provider.exportAllBookCaches();

    expect(exportedFile, isNull);
    expect(provider.error, '没有可导出的缓存');
  });

  test('exportBookCache returns null and sets error on exception', () async {
    final book = Book(
      bookUrl: 'http://example.com/no-cache-book',
      name: 'No Cache Book',
      author: 'Author',
      coverUrl: '',
    );

    final provider = CacheProvider(databaseService: dbService);
    await provider.initialize();

    final exportedFile = await provider.exportBookCache(book);

    expect(exportedFile, isNull);
    expect(provider.error, '导出缓存失败');
  });
}
