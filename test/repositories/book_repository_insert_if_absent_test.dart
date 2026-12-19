import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_path_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = DatabaseService.instance;
  late Database db;
  late BookRepository repository;

  setUp(() async {
    db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await service.recreateSchemaForTest(db);
    await service.setTestDatabase(db);
    repository = BookRepository(databaseService: service);
  });

  tearDown(() async {
    service.clearTestDatabase();
    await db.close();
  });

  test(
    'duplicate chapter keys roll back the book and allow a clean retry',
    () async {
      final chapters = ChapterRepository(databaseService: service);
      final book = Book(bookUrl: 'books/example.txt', name: 'Example');
      final first = BookChapter(
        bookUrl: book.bookUrl,
        url: 'chapter',
        title: 'One',
        index: 0,
        start: 7,
      );
      await expectLater(
        repository.insertLocalBook(book, [first, first], chapters),
        throwsA(isA<DatabaseException>()),
      );
      expect(await repository.getBookByUrl(book.bookUrl), isNull);
      expect(await chapters.getChaptersByBookUrl(book.bookUrl), isEmpty);
      final stored = await repository.insertLocalBook(book, [first], chapters);
      expect(stored.name, 'Example');
      expect((await chapters.getChapterByIndex(stored.bookUrl, 0))?.start, 7);
    },
  );

  test(
    'a local URL collision preserves the existing book and chapters',
    () async {
      final chapters = ChapterRepository(databaseService: service);
      final book = Book(bookUrl: 'books/shared.txt', name: 'Original');
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        url: 'one',
        title: 'Original chapter',
        index: 0,
      );
      await repository.insertLocalBook(book, [chapter], chapters);
      await repository.updateBookProgress(
        bookUrl: book.bookUrl,
        chapterIndex: 0,
        chapterPos: 12,
      );

      await expectLater(
        repository.insertLocalBook(book.copyWith(name: 'Other'), [
          chapter.copyWith(title: 'Other chapter'),
        ], chapters),
        throwsA(isA<DatabaseException>()),
      );

      final stored = (await repository.getBookByUrl(book.bookUrl))!;
      expect(stored.name, 'Original');
      expect(stored.durChapterPos, 12);
      expect(
        (await chapters.getChapterByIndex(book.bookUrl, 0))!.title,
        'Original chapter',
      );
    },
  );

  test(
    'source switch preserves concurrent changes and a conflicting target',
    () async {
      final chapters = ChapterRepository(databaseService: service);
      final old = Book(bookUrl: 'old/book', origin: 'old', name: 'Original');
      final updated = old.copyWith(group: 5, name: 'Custom name');
      final target = old.copyWith(bookUrl: 'new/book', origin: 'new');
      await repository.insertOrUpdateBook(old);
      final snapshot = (await repository.getBookByUrl(old.bookUrl))!;
      await repository.insertOrUpdateBook(updated);
      await expectLater(
        repository.commitSourceChange(snapshot, target, [], chapters, true),
        throwsA(isA<StateError>()),
      );
      final latest = (await repository.getBookByUrl(old.bookUrl))!;
      expect(latest.group, 5);
      expect(latest.name, 'Custom name');
      expect(await repository.getBookByUrl(target.bookUrl), isNull);
      await repository.insertOrUpdateBook(target.copyWith(durChapterPos: 74));
      await expectLater(
        repository.commitSourceChange(latest, target, [], chapters, true),
        throwsA(isA<StateError>()),
      );
      expect(
        (await repository.getBookByUrl(target.bookUrl))?.durChapterPos,
        74,
      );
      expect((await repository.getBookByUrl(old.bookUrl))?.name, 'Custom name');
    },
  );

  test(
    'same URL switch preserves destination chapter bodies offline and fences old index files',
    () async {
      final dir = await Directory.systemTemp.createTemp('source-change-');
      final originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = TestPathProvider(
        temporaryDirectory: dir,
        applicationDocumentsDirectory: dir,
      );
      addTearDown(() async {
        PathProviderPlatform.instance = originalPathProvider;
        await dir.delete(recursive: true);
      });
      final chapters = ChapterRepository(databaseService: service);
      final cache = ChapterCacheRepository(databaseService: service);
      final old = Book(
        bookUrl: 'https://shared.example/book',
        origin: 'old',
        name: 'Example',
      );
      final target = old.copyWith(origin: 'new');
      final one = BookChapter(
        bookUrl: old.bookUrl,
        url: 'chapter-1',
        title: 'One',
        index: 0,
      );
      final two = one.copyWith(url: 'chapter-2', title: 'Two', index: 1);
      final three = one.copyWith(url: 'chapter-3', title: 'Three', index: 2);
      await repository.insertLocalBook(old, [one, two, three], chapters);
      final cacheDir = await cache.getBookCacheDirectory(old.bookUrl);
      await File(
        '${cacheDir.path}/chapter_2.txt',
      ).writeAsString('old third body');
      await cache.writeOnlineChapter(target, one, 'new first body');
      await cache.writeOnlineChapter(target, two, 'new second body');
      expect(await cache.readOnlineChapter(old, three), 'old third body');
      expect(await cache.readOnlineChapter(old, one), isNull);
      final snapshot = (await repository.getBookByUrl(old.bookUrl))!;
      expect(
        await cache.getOfflineReadingRange(snapshot, reversed: false),
        isNull,
      );
      await repository.commitSourceChange(
        snapshot,
        target,
        [one, two, three],
        chapters,
        true,
      );
      final switched = (await repository.getBookByUrl(target.bookUrl))!;
      expect(
        await cache.getOfflineReadingRange(snapshot, reversed: false),
        isNull,
      );
      expect(await cache.getOfflineReadingRange(switched, reversed: false), (
        current: 1,
        end: 2,
      ));
      // Read before any post-commit write, as if the application was interrupted.
      final readerCache = ChapterCacheService(databaseService: service);
      expect(await readerCache.getCachedOnlineChapter(target, three), isNull);
      expect(
        await readerCache.getCachedOnlineChapter(target, one),
        'new first body',
      );
      expect(
        await readerCache.getCachedOnlineChapter(target, two),
        'new second body',
      );
      expect(
        await readerCache.getCachedOnlineChapter(
          target,
          two.copyWith(index: 0),
        ),
        'new second body',
      );
    },
  );

  test(
    'offline summary stops at missing, empty, or corrupt bodies and clears promptly',
    () async {
      final dir = await Directory.systemTemp.createTemp('offline-reading-');
      final originalPathProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = TestPathProvider(
        temporaryDirectory: dir,
        applicationDocumentsDirectory: dir,
      );
      addTearDown(() async {
        PathProviderPlatform.instance = originalPathProvider;
        await dir.delete(recursive: true);
      });
      final chapters = ChapterRepository(databaseService: service);
      final cache = ChapterCacheRepository(databaseService: service);
      final book = Book(
        bookUrl: 'https://example.test/book',
        origin: 'https://example.test/source',
        name: 'Example',
        durChapterIndex: 0,
        durChapterTitle: 'One',
        latestChapterTitle: 'Three',
      );
      final one = BookChapter(
        bookUrl: book.bookUrl,
        url: '1',
        title: 'One',
        index: 0,
      );
      final two = one.copyWith(url: '2', title: 'Two', index: 1);
      final three = one.copyWith(url: '3', title: 'Three', index: 2);
      final heading = one.copyWith(
        url: '4',
        title: 'End',
        index: 3,
        isVolume: true,
      );
      final stored = await repository.insertLocalBook(book, [
        one,
        two,
        three,
        heading,
      ], chapters);

      expect(await cache.hasKnownLatestChapter(stored), isTrue);
      final newer = stored.copyWith(latestChapterTitle: 'Four');
      await db.update(
        'books',
        {'latest_chapter_title': newer.latestChapterTitle},
        where: 'book_url = ?',
        whereArgs: [stored.bookUrl],
      );
      expect(await cache.hasKnownLatestChapter(newer), isFalse);
      expect(await cache.hasKnownLatestChapter(stored), isFalse);
      await db.update(
        'books',
        {'latest_chapter_title': stored.latestChapterTitle},
        where: 'book_url = ?',
        whereArgs: [stored.bookUrl],
      );
      await cache.writeOnlineChapter(stored, one, 'first body');
      await cache.writeOnlineChapter(stored, three, 'third body');
      Future<({int current, int end})?> range() =>
          cache.getOfflineReadingRange(stored, reversed: false);
      expect(await range(), (current: 1, end: 1));
      await cache.writeOnlineChapter(stored, two, 'second body');
      final secondFile = (await cache.findOnlineChapter(stored, two))!;
      await secondFile.writeAsString('');
      expect(await range(), (current: 1, end: 1));
      final firstFile = (await cache.findOnlineChapter(stored, one))!;
      final readerCache = ChapterCacheService(databaseService: service);
      for (final body in [
        ' \n\t\u3000',
        ' {"comic_id":42}',
        '　　502 Bad Gateway',
        '<h1>503 Service Unavailable</h1><hr>nginx',
        '请登录后阅读',
        '<form><input type="password"></form>',
        '本章暂无内容',
        '<img src="[broken]">',
        "<img src='[broken]'>",
      ]) {
        await secondFile.writeAsString(body);
        expect(await range(), (current: 1, end: 1), reason: body);
        expect(await readerCache.getCachedOnlineChapter(stored, two), isNull);
        expect(await readerCache.isOnlineChapterCached(stored, two), isFalse);
        expect(await cache.getCachedChapterIndexes(stored.bookUrl), [0, 2]);
      }
      // UTF-8 sequences and any of the rejected markers can cross a read
      // boundary. A legal image at the end can also disambiguate comic JSON.
      final prefix = 'a' * (64 * 1024 - 4);
      for (final (body, valid) in [
        ('$prefix<img src="[broken]">', false),
        ('{"${prefix.substring(2)}"comic_chapter":1}', false),
        ('$prefix中中文', true),
        ('{"comic_id":42,"$prefix<IMG src="ok">"}', true),
      ]) {
        await secondFile.writeAsString(body);
        expect(
          await readerCache.getCachedOnlineChapter(stored, two) != null,
          valid,
        );
        expect((await range())?.end, valid ? 3 : 1);
      }
      var activeChecks = 0;
      expect(
        await cache.getOfflineReadingRange(
          stored,
          reversed: false,
          isCurrent: () => ++activeChecks < 3,
        ),
        isNull,
      );
      expect(await range(), (current: 1, end: 3));
      await secondFile.writeAsBytes([0x61, 0xff]);
      expect(await range(), (current: 1, end: 1), reason: 'invalid UTF-8');
      expect(await readerCache.getCachedOnlineChapter(stored, two), isNull);
      await firstFile.writeAsBytes([0x61, 0xff]);
      expect(await range(), isNull, reason: 'unreadable saved chapter');
      await cache.writeOnlineChapter(stored, one, 'first body');
      await cache.writeOnlineChapter(stored, two, 'second body');
      expect(await range(), (current: 1, end: 3));
      expect(await cache.getOfflineReadingRange(stored, reversed: true), (
        current: 4,
        end: 4,
      ));

      final legacySecond = File('${secondFile.parent.path}/chapter_1.txt');
      await legacySecond.writeAsString('legacy body');
      await secondFile.writeAsString('  ');
      expect(await range(), (current: 1, end: 1));
      await secondFile.delete();
      expect(await range(), (current: 1, end: 3));
      await legacySecond.writeAsString('  ');
      expect(await range(), (current: 1, end: 1));
      await legacySecond.writeAsString('502 Bad Gateway');
      expect(await range(), (current: 1, end: 1));
      expect(await cache.readOnlineChapter(stored, two), isNull);
      expect(await readerCache.isOnlineChapterCached(stored, two), isFalse);

      final replacement = stored.copyWith(
        origin: 'https://example.test/alternate',
      );
      expect(
        await cache.getOfflineReadingRange(replacement, reversed: false),
        isNull,
      );
      await cache.clearAllCache();
      expect(await range(), isNull);
    },
  );

  for (final sameUrl in [false, true]) {
    test(
      'source switch persists book and TOC atomically (same URL: $sameUrl)',
      () async {
        final chapters = ChapterRepository(databaseService: service);
        final original = Book(
          bookUrl: 'https://old.example/book',
          origin: 'old',
          name: 'Example',
          durChapterPos: 43,
        );
        final oldChapter = BookChapter(
          bookUrl: original.bookUrl,
          url: 'old/1',
          title: 'Original',
          index: 0,
        );
        await repository.insertLocalBook(original, [oldChapter], chapters);
        final snapshot = (await repository.getBookByUrl(original.bookUrl))!;
        final destination = original.copyWith(
          bookUrl: sameUrl ? original.bookUrl : 'https://new.example/book',
          origin: 'new',
          durChapterTitle: 'Replacement',
        );
        final replacement = oldChapter.copyWith(
          bookUrl: destination.bookUrl,
          title: 'Replacement',
        );
        await expectLater(
          repository.commitSourceChange(
            snapshot,
            destination,
            [replacement, replacement],
            chapters,
            true,
          ),
          throwsA(isA<DatabaseException>()),
        );
        expect(
          (await repository.getBookByUrl(original.bookUrl))?.origin,
          'old',
        );
        expect(
          (await chapters.getChapterByIndex(original.bookUrl, 0))?.title,
          'Original',
        );

        var checks = 0;
        expect(
          await repository.commitSourceChange(
            snapshot,
            destination,
            [replacement],
            chapters,
            true,
            canCommit: () => ++checks < 3,
          ),
          isFalse,
        );
        final retained = (await repository.getBookByUrl(original.bookUrl))!;
        expect(retained.origin, 'old');
        expect(retained.durChapterPos, 43);
        expect(
          (await chapters.getChapterByIndex(original.bookUrl, 0))?.title,
          'Original',
        );
        if (!sameUrl) {
          expect(await repository.getBookByUrl(destination.bookUrl), isNull);
          expect(
            await chapters.getChaptersByBookUrl(destination.bookUrl),
            isEmpty,
          );
        }

        await repository.commitSourceChange(
          snapshot,
          destination,
          [replacement],
          chapters,
          true,
        );
        expect(
          (await repository.getBookByUrl(destination.bookUrl))?.origin,
          'new',
        );
        expect(
          (await chapters.getChapterByIndex(destination.bookUrl, 0))?.title,
          'Replacement',
        );
        if (!sameUrl) {
          expect(await repository.getBookByUrl(original.bookUrl), isNull);
          expect(
            await chapters.getChaptersByBookUrl(original.bookUrl),
            isEmpty,
          );
        }
      },
    );
  }

  test(
    'concurrent adds insert exactly one row without replacing the winner',
    () async {
      const url = 'https://example.com/book';
      final candidates = [
        Book(
          bookUrl: url,
          name: 'First',
          durChapterIndex: 4,
          durChapterPos: 28,
        ),
        Book(
          bookUrl: url,
          name: 'Second',
          durChapterIndex: 9,
          durChapterPos: 56,
        ),
      ];
      final otherRepository = BookRepository(databaseService: service);
      final results = await Future.wait([
        repository.insertBookIfAbsent(candidates[0]),
        otherRepository.insertBookIfAbsent(candidates[1]),
      ]);

      expect(results, unorderedEquals([true, false]));
      final winner = candidates[results.indexOf(true)];
      final saved = (await repository.getAllBooks()).single;
      expect(saved.name, winner.name);
      expect(saved.durChapterIndex, winner.durChapterIndex);
      expect(saved.durChapterPos, winner.durChapterPos);
    },
  );

  test('stale discovery data cannot overwrite newly saved progress', () async {
    const url = 'https://example.com/book';
    expect(await repository.getBookByUrl(url), isNull);
    final stale = Book(bookUrl: url, name: 'Discovery title');
    await repository.insertOrUpdateBook(
      stale.copyWith(
        name: 'Shelf title',
        durChapterIndex: 12,
        durChapterPos: 345,
        durChapterTitle: 'Chapter 13',
        durChapterTime: 123456,
      ),
    );

    expect(await repository.insertBookIfAbsent(stale), isFalse);
    final saved = (await repository.getBookByUrl(url))!;
    expect(saved.name, 'Shelf title');
    expect(saved.durChapterIndex, 12);
    expect(saved.durChapterPos, 345);
    expect(saved.durChapterTitle, 'Chapter 13');
    expect(saved.durChapterTime, 123456);
  });
}
