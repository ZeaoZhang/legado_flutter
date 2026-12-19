import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/book_search_websocket.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';

class _FakeBookSourceRepository extends BookSourceRepository {
  _FakeBookSourceRepository(this._sources);

  final List<BookSource> _sources;

  @override
  Future<List<BookSource>> getAllBookSources({String? orderBy}) async =>
      _sources;
}

class _FakeBookSourceService extends BookSourceService {
  _FakeBookSourceService({required this.responses, required this.delays})
    : super(BookSourceRepository());

  final Map<String, List<SearchBook>> responses;
  final Map<String, Duration> delays;

  @override
  Future<List<SearchBook>> searchBook(
    BookSource source,
    String name, {
    String? author,
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
    int maxResults = 0,
    int page = 1,
    String? searchId,
  }) async {
    final delay = delays[source.bookSourceName] ?? Duration.zero;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return responses[source.bookSourceName] ?? const <SearchBook>[];
  }
}

void main() {
  test('search websocket streams result batches per source', () async {
    final sources = <BookSource>[
      BookSource(
        bookSourceUrl: 'https://source-a.example',
        bookSourceName: '源A',
        searchUrl: 'https://source-a.example/search?q={{key}}',
        enabled: true,
      ),
      BookSource(
        bookSourceUrl: 'https://source-b.example',
        bookSourceName: '源B',
        searchUrl: 'https://source-b.example/search?q={{key}}',
        enabled: true,
      ),
    ];

    final fakeRepository = _FakeBookSourceRepository(sources);
    final fakeService = _FakeBookSourceService(
      responses: {
        '源A': <SearchBook>[
          SearchBook.create(
            bookUrl: 'https://source-a.example/book-1',
            name: '萌师在上',
            author: '作者A',
            originName: '源A',
            origin: 'https://source-a.example',
          ),
        ],
        '源B': <SearchBook>[
          SearchBook.create(
            bookUrl: 'https://source-b.example/book-2',
            name: '帝皇在上',
            author: '滚不开',
            originName: '源B',
            origin: 'https://source-b.example',
          ),
        ],
      },
      delays: {
        '源A': const Duration(milliseconds: 10),
        '源B': const Duration(milliseconds: 30),
      },
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
    });

    server.listen((request) async {
      final webSocket = await WebSocketTransformer.upgrade(request);
      BookSearchWebSocket(
        webSocket,
        repository: fakeRepository,
        bookSourceService: fakeService,
      );
    });

    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/searchBook',
    );
    addTearDown(() async {
      await client.close();
    });

    final batches = <List<Map<String, dynamic>>>[];
    final done = Completer<void>();

    client.listen(
      (event) {
        if (event == 'ping') {
          return;
        }
        final decoded = jsonDecode(event as String);
        if (decoded is List) {
          batches.add(
            decoded.cast<Map>().map((item) {
              return item.map<String, dynamic>(
                (key, value) => MapEntry('$key', value),
              );
            }).toList(),
          );
        }
      },
      onDone: () => done.complete(),
      onError: (Object error) {
        if (!done.isCompleted) {
          done.completeError(error);
        }
      },
    );

    client.add(jsonEncode({'key': '帝皇在上'}));
    await done.future.timeout(const Duration(seconds: 2));

    expect(batches, hasLength(2));
    expect(batches.first, hasLength(1));
    expect(batches.first.first['originName'], '源A');
    expect(batches.first.first['origin_name'], '源A');
    expect(batches.first.first['bookUrl'], 'https://source-a.example/book-1');
    expect(batches.first.first['book_url'], 'https://source-a.example/book-1');
    expect(batches.first.first['name'], '萌师在上');

    expect(batches.last, hasLength(1));
    expect(batches.last.first['originName'], '源B');
    expect(batches.last.first['origin_name'], '源B');
    expect(batches.last.first['name'], '帝皇在上');
    expect(batches.last.first['author'], '滚不开');
  });

  test('search websocket completion counts empty-result sources', () async {
    final sources = <BookSource>[
      BookSource(
        bookSourceUrl: 'https://source-a.example',
        bookSourceName: '源A',
        searchUrl: 'https://source-a.example/search?q={{key}}',
        enabled: true,
      ),
      BookSource(
        bookSourceUrl: 'https://source-empty.example',
        bookSourceName: '空结果源',
        searchUrl: 'https://source-empty.example/search?q={{key}}',
        enabled: true,
      ),
    ];

    final fakeRepository = _FakeBookSourceRepository(sources);
    final fakeService = _FakeBookSourceService(
      responses: {
        '源A': <SearchBook>[
          SearchBook.create(
            bookUrl: 'https://source-a.example/book-1',
            name: '斗破苍穹',
            author: '天蚕土豆',
            originName: '源A',
            origin: 'https://source-a.example',
          ),
        ],
        '空结果源': const <SearchBook>[],
      },
      delays: const <String, Duration>{},
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
    });

    server.listen((request) async {
      final webSocket = await WebSocketTransformer.upgrade(request);
      BookSearchWebSocket(
        webSocket,
        repository: fakeRepository,
        bookSourceService: fakeService,
      );
    });

    final client = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}/searchBook',
    );
    addTearDown(() async {
      await client.close();
    });

    Map<String, dynamic>? completion;
    final done = Completer<void>();

    client.listen(
      (event) {
        if (event == 'ping') {
          return;
        }
        final decoded = jsonDecode(event as String);
        if (decoded is Map) {
          completion = decoded.map<String, dynamic>(
            (key, value) => MapEntry('$key', value),
          );
        }
      },
      onDone: () => done.complete(),
      onError: (Object error) {
        if (!done.isCompleted) {
          done.completeError(error);
        }
      },
    );

    client.add(jsonEncode({'key': '斗破苍穹', 'includeCompletion': true}));
    await done.future.timeout(const Duration(seconds: 2));

    expect(completion, isNotNull);
    expect(completion!['type'], 'completed');
    expect(completion!['completedSources'], sources.length);
    expect(completion!['totalSources'], sources.length);
    expect(completion!['resultCount'], 1);
  });
}
