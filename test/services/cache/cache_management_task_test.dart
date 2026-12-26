import 'dart:async';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/cache/cache_management_service.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _book = Book(bookUrl: 'https://example.invalid/book', name: 'Test');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Downloads downloads;
  late _Chapters chapters;
  late CacheManagementService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    downloads = _Downloads();
    chapters = _Chapters();
    service = CacheManagementService(
      databaseService: DatabaseService.instance,
      bookRepository: _Books(),
      chapterRepository: chapters,
      chapterCacheService: downloads,
    );
  });
  tearDown(() => service.dispose());

  test(
    'empty selection does not publish a misleading completed task',
    () async {
      await expectLater(
        service.createCacheTask(book: _book, chapterIndexes: []),
        throwsArgumentError,
      );
      expect(service.getAllTasks(), isEmpty);
    },
  );

  test('downloads only selected chapters and tracks actual outcomes', () async {
    final task = await service.createCacheTask(
      book: _book,
      chapterIndexes: [2, 0],
    );
    await service.startCacheTask(task.taskId);

    expect(downloads.urls, {0: 'chapter-1', 2: 'chapter-3'});
    final done = service.getTask(task.taskId)!;
    expect(done.completedIndexes, [0]);
    expect(done.failedIndexes, [2]);
    expect(done.progress, 50);
  });

  test(
    'URL selection preserves display order and skips volume positions',
    () async {
      chapters.order = ['chapter-0', 'volume', 'chapter-1', 'chapter-2'];
      final task = await service.cacheChapterUrls(_book, [
        'chapter-2',
        'chapter-1',
      ]);
      expect(task.chapterIndexes, [3, 2]);
      if (!service.getTask(task.taskId)!.isCompleted) {
        await service
            .getTaskStream(task.taskId)!
            .firstWhere((t) => t.isCompleted);
      }
      expect(downloads.urls, {3: null, 2: 'chapter-2'});
      await expectLater(
        service.cacheChapterUrls(_book, ['volume']),
        throwsStateError,
      );
    },
  );

  test(
    'retry follows the failed URL after insertion, not its old index',
    () async {
      final task = await service.createCacheTask(
        book: _book,
        chapterIndexes: [2, 0],
      );
      await service.startCacheTask(task.taskId);
      final failed = CacheTask.fromJson(service.getTask(task.taskId)!.toJson());
      chapters.order = [
        'new',
        'chapter-0',
        'chapter-1',
        'chapter-2',
        'chapter-3',
      ];
      downloads.urls.clear();

      final retry = await service.retryTask(failed);
      if (!service.getTask(retry.taskId)!.isCompleted) {
        await service
            .getTaskStream(retry.taskId)!
            .firstWhere((t) => t.isCompleted);
      }
      expect(downloads.urls, {3: 'chapter-3'});
      expect(service.getTask(retry.taskId)!.isSuccess, isTrue);
    },
  );

  test('resume skips a successful URL even when its index is reused', () async {
    final task = await service.createCacheTask(
      book: _book,
      chapterIndexes: [0, 1],
    );
    downloads.blockedIndex = 1;
    downloads.release = Completer<void>();
    final run = service.startCacheTask(task.taskId);
    await service
        .getTaskStream(task.taskId)!
        .firstWhere((t) => t.completedCount == 1);
    service.pauseTask(task.taskId);
    downloads.release!.complete();
    await run;
    chapters.order = ['chapter-1', 'chapter-2'];
    downloads.urls.clear();
    await service.startCacheTask(task.taskId);
    expect(downloads.urls, {0: 'chapter-2'});
    expect(service.getTask(task.taskId)!.isSuccess, isTrue);
  });

  for (final order in [
    ['chapter-0', 'chapter-2'],
    ['chapter-0', 'chapter-1', 'chapter-1'],
  ]) {
    test(
      'missing or ambiguous target refuses the whole range: $order',
      () async {
        final task = await service.createCacheTask(
          book: _book,
          chapterIndexes: [0, 1],
        );
        downloads.blockedIndex = 1;
        downloads.release = Completer<void>();
        final run = service.startCacheTask(task.taskId);
        await service
            .getTaskStream(task.taskId)!
            .firstWhere((t) => t.completedCount == 1);
        service.pauseTask(task.taskId);
        downloads.release!.complete();
        await run;
        chapters.order = order;
        downloads.urls.clear();
        await service.startCacheTask(task.taskId);
        final failed = service.getTask(task.taskId)!;
        expect(failed.status, CacheTaskStatus.failed);
        expect(failed.error, contains('重新选择范围'));
        await expectLater(service.retryTask(failed), throwsStateError);
        expect(downloads.urls, isEmpty);
        expect(service.getAllTasks(), hasLength(1));
      },
    );
  }

  test(
    'the initial directory must identify each selected chapter uniquely',
    () async {
      for (final order in [
        ['chapter-0', 'chapter-0'],
        ['chapter-0', ' '],
      ]) {
        chapters.order = order;
        await expectLater(
          service.createCacheTask(book: _book, chapterIndexes: [1]),
          throwsStateError,
        );
      }
      expect(service.getAllTasks(), isEmpty);
    },
  );

  test('legacy tasks without chapter URLs cannot retry by position', () async {
    final legacy = CacheTask(
      taskId: 'old',
      bookUrl: _book.bookUrl,
      bookName: _book.name,
      chapterIndexes: [1],
      status: CacheTaskStatus.failed,
      createTime: DateTime(2026),
    );
    await expectLater(service.retryTask(legacy), throwsStateError);
    expect(downloads.urls, isEmpty);
  });

  test(
    'cancel signals active downloads and does not launch queued chapters',
    () async {
      downloads.release = Completer<void>();
      final task = await service.createCacheTask(
        book: _book,
        chapterIndexes: List.generate(11, (i) => i),
      );
      final run = service.startCacheTask(task.taskId);
      await downloads.started.future;
      service.cancelTask(task.taskId);
      expect(downloads.token!.isCancelled, isTrue);
      downloads.release!.complete();
      await run;
      expect(downloads.urls, isNot(contains(10)));
      expect(service.getTask(task.taskId)!.status, CacheTaskStatus.cancelled);
    },
  );

  test(
    'a chapter timeout settles before retry and leaves its task alive',
    () async {
      final api = _ControlledContent();
      final cache = _UncachedService(api);
      final manager = _manager(cache);
      addTearDown(manager.dispose);
      final deadline = Completer<void Function()>();
      final task = await manager.createCacheTask(
        book: _book,
        chapterIndexes: [0, 1],
      );
      final run = runZoned(
        () => manager.startCacheTask(task.taskId),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            if (duration != ChapterCacheService.downloadTimeout) {
              return parent.createTimer(zone, duration, callback);
            }
            if (!deadline.isCompleted) deadline.complete(callback);
            return parent.createTimer(zone, const Duration(hours: 1), callback);
          },
        ),
      );
      final timedOut = await api.next();
      final sibling = await api.next();
      try {
        expect(timedOut.index, 0);
        expect(sibling.index, 1);
        expect(cache.isChapterCaching(_book.bookUrl, 0), isTrue);
        (await deadline.future)();
        await timedOut.token!.whenCancel;
        expect(sibling.token!.isCancelled, isFalse);
        expect(cache.isChapterCaching(_book.bookUrl, 1), isTrue);
      } finally {
        timedOut.finish('late response');
        sibling.finish('chapter text');
      }
      await run;
      expect(manager.getTask(task.taskId)!.status, CacheTaskStatus.completed);
      expect(manager.getTask(task.taskId)!.completedIndexes, [1]);
      expect(manager.getTask(task.taskId)!.failedIndexes, [0]);
      expect(cache.isChapterCaching(_book.bookUrl, 0), isFalse);

      final retry = await manager.createCacheTask(
        book: _book,
        chapterIndexes: [0],
      );
      final retryRun = manager.startCacheTask(retry.taskId);
      final attempt = await api.next();
      expect(attempt.index, 0);
      expect(attempt.token!.isCancelled, isFalse);
      attempt.finish('chapter text');
      await retryRun;
      expect(manager.getTask(retry.taskId)!.completedIndexes, [0]);
    },
  );

  test(
    'a timed out chapter finishes even when a source ignores cancellation',
    () async {
      final api = _ControlledContent();
      final cache = _UncachedService(api);
      final manager = _manager(cache);
      addTearDown(manager.dispose);
      final deadline = Completer<void Function()>();
      final task = await manager.createCacheTask(
        book: _book,
        chapterIndexes: [0],
      );
      final run = runZoned(
        () => manager.startCacheTask(task.taskId),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            if (duration == ChapterCacheService.downloadTimeout) {
              deadline.complete(callback);
            }
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
      final pending = await api.next();
      (await deadline.future)();
      try {
        await run.timeout(const Duration(seconds: 2));
        expect(manager.getTask(task.taskId)!.failedIndexes, [0]);
        expect(manager.getTask(task.taskId)!.status, CacheTaskStatus.failed);
      } finally {
        pending.finish('late');
      }
      await Future<void>.delayed(Duration.zero);
      expect(cache.writes, isEmpty);
    },
  );

  for (final limit in [1, 3, 10]) {
    test('persisted limit $limit applies across tasks and books', () async {
      SharedPreferences.setMockInitialValues({'cache.max_concurrent': limit});
      final api = _ControlledContent();
      final managers = List.generate(3, (_) => _manager(_UncachedService(api)));
      for (final manager in managers) {
        addTearDown(manager.dispose);
      }
      final runs = <Future<void>>[];
      for (var i = 0; i < managers.length; i++) {
        final book = Book(bookUrl: '${_book.bookUrl}/$i', name: 'Book $i');
        final task = await managers[i].createCacheTask(
          book: book,
          chapterIndexes: [0, 1, 2, 3],
        );
        runs.add(managers[i].startCacheTask(task.taskId));
      }
      final active = [for (var i = 0; i < limit; i++) await api.next()];
      await Future<void>.delayed(Duration.zero);
      expect(api.started, limit);
      for (var i = limit; i < 12; i++) {
        active.removeAt(0).finish('chapter text');
        active.add(await api.next());
        await Future<void>.delayed(Duration.zero);
        expect(api.started, i + 1);
      }
      for (final attempt in active) {
        attempt.finish('chapter text');
      }
      await Future.wait(runs);
      for (final manager in managers) {
        expect(manager.getAllTasks().single.completedCount, 4);
      }
    });
  }

  test('three timed-out downloads still block the queued fourth', () async {
    final api = _ControlledContent();
    final manager = _manager(_UncachedService(api));
    addTearDown(manager.dispose);
    final task = await manager.createCacheTask(
      book: _book,
      chapterIndexes: [0, 1, 2],
    );
    final deadlines = <void Function()>[];
    final run = runZoned(
      () => manager.startCacheTask(task.taskId),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (duration == ChapterCacheService.downloadTimeout) {
            deadlines.add(callback);
          }
          return parent.createTimer(zone, duration, callback);
        },
      ),
    );
    final active = [for (var i = 0; i < 3; i++) await api.next()];
    final fourth = await manager.createCacheTask(
      book: Book(bookUrl: '${_book.bookUrl}/second', name: 'Second'),
      chapterIndexes: [3],
    );
    final fourthRun = manager.startCacheTask(fourth.taskId);
    try {
      expect(deadlines, hasLength(3));
      for (final deadline in deadlines) {
        deadline();
      }
      await run.timeout(const Duration(seconds: 2));
      expect(manager.getTask(task.taskId)!.status, CacheTaskStatus.failed);
      expect(
        manager.getTask(task.taskId)!.failedIndexes,
        unorderedEquals([0, 1, 2]),
      );
      expect(api.started, 3);

      active.first.result.completeError(StateError('late network failure'));
      final next = await api.next();
      expect(next.index, 3);
      next.finish('chapter text');
      await fourthRun;
      expect(manager.getTask(fourth.taskId)!.completedIndexes, [3]);
    } finally {
      for (final attempt in active) {
        if (!attempt.result.isCompleted) attempt.finish('late response');
      }
      manager.cancelTask(fourth.taskId);
      await fourthRun;
    }
  });

  test('shared limit drops cancelled and paused work across tasks', () async {
    final api = _ControlledContent();
    final manager = _manager(_UncachedService(api));
    final other = _manager(_UncachedService(api));
    addTearDown(manager.dispose);
    addTearDown(other.dispose);
    final occupied = await manager.createCacheTask(
      book: _book,
      chapterIndexes: [0, 1, 2],
    );
    final run = manager.startCacheTask(occupied.taskId);
    final active = [for (var i = 0; i < 3; i++) await api.next()];
    final second = Book(bookUrl: '${_book.bookUrl}/second', name: 'Second');
    final cancelled = await other.createCacheTask(
      book: second,
      chapterIndexes: [0],
    );
    final paused = await other.createCacheTask(
      book: second,
      chapterIndexes: [1],
    );
    final cancelledRun = other.startCacheTask(cancelled.taskId);
    final pausedRun = other.startCacheTask(paused.taskId);
    await Future<void>.delayed(Duration.zero);
    expect(api.started, 3);
    other.cancelTask(cancelled.taskId);
    other.pauseTask(paused.taskId);
    await Future.wait([cancelledRun, pausedRun]);
    expect(other.getTask(cancelled.taskId)!.status, CacheTaskStatus.cancelled);
    expect(other.getTask(paused.taskId)!.status, CacheTaskStatus.paused);

    final resumed = other.startCacheTask(paused.taskId);
    await Future<void>.delayed(Duration.zero);
    expect(api.started, 3);
    manager.pauseTask(occupied.taskId);
    await Future.wait(active.map((attempt) => attempt.token!.whenCancel));
    expect(api.started, 3); // cancellation has not settled the operations yet
    for (final attempt in active) {
      attempt.finish(null);
    }
    await run;
    final next = await api.next();
    expect(next.index, 1);
    next.finish('chapter text');
    await resumed;
    expect(api.started, 4);
    expect(other.getTask(paused.taskId)!.completedIndexes, [1]);
  });
}

class _Downloads extends Fake implements ChapterCacheService {
  final Map<int, String?> urls = {};
  final started = Completer<void>();
  Completer<void>? release;
  int? blockedIndex;
  CancelToken? token;

  @override
  Future<bool> cacheChapter(
    Book book,
    BookChapter chapter, {
    bool forceRefresh = false,
    String? nextChapterUrl,
    bool propagateAuthException = false,
    bool reportConnectionFailure = false,
    CancelToken? cancelToken,
  }) async {
    urls[chapter.index] = nextChapterUrl;
    token = cancelToken;
    if (urls.length == 10) started.complete();
    if (blockedIndex == null || chapter.index == blockedIndex) {
      await release?.future;
    }
    return chapter.index != 2;
  }
}

class _Books extends Fake implements BookRepository {
  @override
  Future<Book?> getBookByUrl(String bookUrl) async =>
      Book(bookUrl: bookUrl, name: 'Test');
}

class _Chapters extends Fake implements ChapterRepository {
  List<String> order = List.generate(11, (i) => 'chapter-$i');

  @override
  Future<int> updateChapterCacheStatus(
    String bookUrl,
    int index,
    bool isCached,
  ) async => 1;

  @override
  Future<int> updateChapter(BookChapter chapter) async => 1;
  @override
  Future<List<BookChapter>> getChaptersByBookUrl(
    String bookUrl, {
    String? orderBy,
  }) async => List.generate(
    order.length,
    (i) => BookChapter(
      bookUrl: bookUrl,
      url: order[i],
      isVolume: order[i] == 'volume',
      title: 'Chapter $i',
      index: i,
    ),
  );
}

CacheManagementService _manager(ChapterCacheService cache) =>
    CacheManagementService(
      databaseService: DatabaseService.instance,
      bookRepository: _Books(),
      chapterRepository: _Chapters(),
      chapterCacheService: cache,
    );

class _UncachedService extends ChapterCacheService {
  _UncachedService(BookContentApi api) : this._(api, _TrackedCache());

  _UncachedService._(BookContentApi api, this._storage)
    : super(
        bookContentApi: api,
        chapterRepository: _Chapters(),
        chapterCacheRepository: _storage,
      );

  final _TrackedCache _storage;
  List<int> get writes => _storage.writes;
}

class _TrackedCache extends Fake implements ChapterCacheRepository {
  final writes = <int>[];

  @override
  Future<String?> readOnlineChapter(Book book, BookChapter chapter) async =>
      null;

  @override
  Future<void> writeOnlineChapter(
    Book book,
    BookChapter chapter,
    String body,
  ) async {
    writes.add(chapter.index);
  }
}

class _ControlledContent extends Fake implements BookContentApi {
  final _calls = StreamController<_Attempt>();
  late final _attempts = StreamIterator(_calls.stream);
  int started = 0;

  _ControlledContent() {
    addTearDown(() async {
      await _attempts.cancel();
      await _calls.close();
    });
  }

  Future<_Attempt> next() async {
    expect(
      await _attempts.moveNext().timeout(const Duration(seconds: 2)),
      isTrue,
    );
    return _attempts.current;
  }

  @override
  Future<String?> getChapterContent(
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    CancelToken? cancelToken,
  }) {
    started++;
    final attempt = _Attempt(chapter.index, cancelToken);
    _calls.add(attempt);
    return attempt.result.future;
  }
}

class _Attempt {
  _Attempt(this.index, this.token);
  final int index;
  final CancelToken? token;
  final result = Completer<String?>();

  void finish(String? content) => result.complete(content);
}
