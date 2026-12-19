import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/sync/bookmark_sync.dart';
import 'package:legado_ios/models/sync/sync_package.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/services/sync/bookmark_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'memory_webdav_service.dart';

const _url = 'book';
const _path = 'bookmarks/Book_Author_bookmarks.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Notes notes;
  late _WebDav remote;
  late BookmarkSyncService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notes = _Notes();
    remote = _WebDav();
    service = BookmarkSyncService(
      bookmarkRepository: notes,
      bookRepository: _Books(),
      webDavService: remote,
    );
  });

  test('sync all restores notes for library books with none locally', () async {
    remote.writeText(_path, _snapshot([_note(1)]));

    final result = await service.syncAllBookmarks(
      conflictResolution: ConflictAction.useLocal,
    );

    expect(result.success, isTrue, reason: result.error);
    expect(notes.data.values.single.content, 'note');

    expect(remote.probes, hasLength(2));
    expect(remote.downloads, [_path]);
    expect(remote.createAttempts, isEmpty);
    expect(remote.uploadPaths, isEmpty);
  });

  test(
    'legacy skip accepts reordered records without rewriting either side',
    () async {
      notes.data.addAll({1: _note(1), 2: _note(2)});
      remote.writeText(_path, _snapshot([_note(2), _note(1)]));

      final result = await service.syncBookmarks(
        'Book',
        'Author',
        conflictResolution: ConflictAction.skip,
      );

      expect(result.success, isTrue, reason: result.error);
      expect(result.stats?.bookmarksConflicts, 0);
      expect(notes.writes, 0);
      expect(remote.uploadPaths, isEmpty);
    },
  );

  test('a filename collision cannot import another book’s bookmarks', () async {
    remote.writeText(
      _path,
      jsonEncode(
        BookmarkSync.fromBookmarks('Other', 'Author', [_note(1)]).toJson(),
      ),
    );
    final result = await service.syncBookmarks('Book', 'Author');
    expect(result.success, isFalse);
    expect(notes.writes, 0);
    expect(remote.uploadPaths, isEmpty);
  });

  test('cancellation after probing prevents download', () async {
    remote.writeText(_path, _snapshot([_note(1)]));

    final result = await service.syncBookmarks(
      'Book',
      'Author',
      isCancelled: () => remote.probes.isNotEmpty,
    );

    expect(result.success, isFalse);
    expect(remote.downloads, isEmpty);
    expect(notes.writes, 0);
  });

  test('missing file with local records is created conditionally', () async {
    notes.data[1] = _note(1);

    final result = await service.syncBookmarks('Book', 'Author');

    expect(result.success, isTrue, reason: result.error);
    expect(remote.createAttempts, [_path]);
    expect(remote.downloads, isEmpty);
    expect(_remoteNotes(remote), {1: 'note'});
  });

  test('direct upload with no local records leaves remote untouched', () async {
    remote.writeText(_path, _snapshot([_note(1)]));

    final result = await service.uploadBookmarks('Book', 'Author');

    expect(result.success, isTrue, reason: result.error);
    expect(remote.uploadPaths, isEmpty);
    expect(_remoteNotes(remote), {1: 'note'});
    expect(notes.writes, 0);
    expect(remote.probes, isEmpty);
  });

  test(
    'legacy skip rejects different sets even without a shared record ID',
    () async {
      notes.data[1] = _note(1);
      remote.writeText(_path, _snapshot([_note(2)]));

      final result = await service.syncBookmarks(
        'Book',
        'Author',
        conflictResolution: ConflictAction.skip,
      );

      expect(result.success, isFalse);
      expect(result.error, contains('冲突'));
      expect(notes.writes, 0);
      expect(remote.uploadPaths, isEmpty);
    },
  );

  test(
    'merge preserves disjoint changes from both clients after a race',
    () async {
      notes.data[1] = _note(1, 'local');
      remote.concurrentSnapshot = _snapshot([_note(2, 'winner')]);

      final result = await service.syncBookmarks('Book', 'Author');

      expect(result.success, isTrue, reason: result.error);
      expect(notes.data[1]?.content, 'local');
      expect(notes.data[2]?.content, 'winner');
      expect(_remoteNotes(remote), {1: 'local', 2: 'winner'});
    },
  );

  for (final action in ConflictAction.values) {
    test('conditional-create loser reads winner and applies $action', () async {
      notes.data[1] = _note(1, 'local');
      remote.concurrentSnapshot = _snapshot([_note(1, 'winner'), _note(2)]);

      final result = await service.syncBookmarks(
        'Book',
        'Author',
        conflictResolution: action,
      );

      expect(remote.probes, [_path]);
      expect(remote.createAttempts, [_path]);
      expect(remote.downloads, [_path]);
      switch (action) {
        case ConflictAction.skip:
          expect(result.success, isFalse);
          expect(result.error, contains('冲突'));
          expect(notes.writes, 0);
          expect(remote.uploadPaths, isEmpty);
          expect(_remoteNotes(remote), {1: 'winner', 2: 'note'});
        case ConflictAction.useLocal:
          expect(result.success, isTrue, reason: result.error);
          expect(notes.writes, 0);
          expect(_remoteNotes(remote), {1: 'local'});
        case ConflictAction.useRemote:
        case ConflictAction.merge:
          expect(result.success, isTrue, reason: result.error);
          expect(notes.data[1]?.content, 'winner');
          expect(notes.data[2]?.content, 'note');
          expect(remote.uploadPaths, isEmpty);
          expect(_remoteNotes(remote), {1: 'winner', 2: 'note'});
      }
    });
  }
}

Bookmark _note(int id, [String text = 'note']) => Bookmark(
  time: id,
  chapterPos: 1,
  bookText: 'excerpt',
  bookName: 'Book',
  bookAuthor: 'Author',
  chapterIndex: 0,
  chapterName: 'Chapter',
  content: text,
);

String _snapshot(List<Bookmark> notes) => jsonEncode(
  BookmarkSync.fromBookmarks(
    'Book',
    'Author',
    notes,
    deviceId: 'another-device',
  ).toJson(),
);

Map<int, String> _remoteNotes(_WebDav remote) {
  final snapshot = BookmarkSync.fromJson(
    jsonDecode(remote.readText(_path)) as Map<String, dynamic>,
  );
  return {for (final item in snapshot.bookmarks) item.time: item.content};
}

class _Books extends Fake implements BookRepository {
  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async => [
    Book(bookUrl: _url, name: 'Book', author: 'Author'),
    Book(bookUrl: 'empty', name: 'Empty', author: 'Author'),
  ];
}

class _Notes extends Fake implements BookmarkRepository {
  final data = <int, Bookmark>{};
  int writes = 0;

  @override
  Future<List<Bookmark>> getAllBookmarks() async => data.values.toList();

  @override
  Future<List<Bookmark>> getBookmarksByBook(String name, String author) async =>
      data.values
          .where((note) => note.bookName == name && note.bookAuthor == author)
          .toList();

  @override
  Future<void> insertBookmarks(List<Bookmark> bookmarks) async {
    for (final bookmark in bookmarks) {
      data[bookmark.time] = bookmark;
      writes++;
    }
  }
}

class _WebDav extends MemoryWebDavService {
  final probes = <String>[];
  final downloads = <String>[];
  final createAttempts = <String>[];
  String? concurrentSnapshot;

  @override
  Future<bool> exists(String remotePath) {
    probes.add(remotePath);
    return super.exists(remotePath);
  }

  @override
  Future<Uint8List> download(String remotePath) {
    downloads.add(remotePath);
    return super.download(remotePath);
  }

  @override
  Future<bool> createIfAbsent(
    String remotePath,
    List<int> bytes, {
    bool Function()? isCancelled,
  }) {
    createAttempts.add(remotePath);
    final winner = concurrentSnapshot;
    if (winner != null) {
      writeText(remotePath, winner);
    }
    return super.createIfAbsent(remotePath, bytes, isCancelled: isCancelled);
  }
}
