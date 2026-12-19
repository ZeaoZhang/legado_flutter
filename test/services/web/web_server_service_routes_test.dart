import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_server_config.dart';
import 'package:legado_ios/apis/web/web_server_service.dart' as api_web;
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/web/web_server_service.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

class _HttpResult {
  const _HttpResult({
    required this.statusCode,
    required this.contentType,
    required this.body,
    this.headers = const {},
  });

  final int statusCode;
  final String? contentType;
  final String body;
  final Map<String, String> headers;
}

class _BinaryHttpResult {
  const _BinaryHttpResult({
    required this.statusCode,
    required this.contentType,
    required this.bodyBytes,
  });

  final int statusCode;
  final String? contentType;
  final List<int> bodyBytes;
}

Future<_HttpResult> _request(
  Uri uri, {
  String method = 'GET',
  String? requestBody,
  String? cookie,
}) async {
  final socket = await Socket.connect(uri.host, uri.port);
  final requestTarget = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
  try {
    socket.write(
      '$method ${requestTarget.isEmpty ? '/' : requestTarget} HTTP/1.1\r\n',
    );
    socket.write('Host: ${uri.host}:${uri.port}\r\n');
    if (cookie != null) socket.write('Cookie: $cookie\r\n');
    if (requestBody != null) {
      socket.write('Content-Type: application/json\r\n');
      socket.write('Content-Length: ${utf8.encode(requestBody).length}\r\n');
    }
    socket.write('Connection: close\r\n');
    socket.write('\r\n');
    if (requestBody != null) {
      socket.write(requestBody);
    }
    await socket.flush();

    final rawResponse = await utf8.decoder.bind(socket).join();
    final separatorIndex = rawResponse.indexOf('\r\n\r\n');
    final headerSection = separatorIndex >= 0
        ? rawResponse.substring(0, separatorIndex)
        : rawResponse;
    final body = separatorIndex >= 0
        ? rawResponse.substring(separatorIndex + 4)
        : '';

    final headerLines = headerSection.split('\r\n');
    final statusCode = int.parse(headerLines.first.split(' ')[1]);
    final headers = <String, String>{};
    for (final line in headerLines.skip(1)) {
      final split = line.indexOf(':');
      if (split < 0) continue;
      headers[line.substring(0, split).toLowerCase()] = line
          .substring(split + 1)
          .trim();
    }

    return _HttpResult(
      statusCode: statusCode,
      contentType: headers['content-type']?.split(';').first,
      body: body,
      headers: headers,
    );
  } finally {
    await socket.close();
  }
}

Future<_HttpResult> _get(Uri uri) async => _request(uri);

Future<_HttpResult> _postJson(Uri uri, Map<String, dynamic> body) async {
  return _request(uri, method: 'POST', requestBody: jsonEncode(body));
}

Future<_HttpResult> _openSse(Uri uri) async {
  final socket = await Socket.connect(uri.host, uri.port);
  final requestTarget = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
  try {
    socket.write(
      'GET ${requestTarget.isEmpty ? '/' : requestTarget} HTTP/1.1\r\n',
    );
    socket.write('Host: ${uri.host}:${uri.port}\r\n');
    socket.write('Accept: text/event-stream\r\n');
    socket.write('\r\n');
    await socket.flush();

    final bytes = <int>[];
    await for (final chunk in socket.timeout(const Duration(seconds: 5))) {
      bytes.addAll(chunk);
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.contains('\r\n\r\n')) {
        break;
      }
    }

    final headerSection = utf8
        .decode(bytes, allowMalformed: true)
        .split('\r\n\r\n')
        .first;
    final headerLines = headerSection.split('\r\n');
    final statusCode = int.parse(headerLines.first.split(' ')[1]);
    String? contentType;
    for (final line in headerLines.skip(1)) {
      final lowerLine = line.toLowerCase();
      if (lowerLine.startsWith('content-type:')) {
        contentType = line
            .split(':')
            .sublist(1)
            .join(':')
            .trim()
            .split(';')
            .first;
        break;
      }
    }

    return _HttpResult(
      statusCode: statusCode,
      contentType: contentType,
      body: '',
    );
  } finally {
    await socket.close();
  }
}

Future<_BinaryHttpResult> _getBytes(Uri uri) async {
  final socket = await Socket.connect(uri.host, uri.port);
  final requestTarget = uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
  try {
    socket.write(
      'GET ${requestTarget.isEmpty ? '/' : requestTarget} HTTP/1.1\r\n',
    );
    socket.write('Host: ${uri.host}:${uri.port}\r\n');
    socket.write('Connection: close\r\n');
    socket.write('\r\n');
    await socket.flush();

    final bytes = await socket.fold<List<int>>(
      <int>[],
      (previous, element) => previous..addAll(element),
    );

    final headerSeparator = <int>[13, 10, 13, 10];
    int separatorIndex = -1;
    for (var i = 0; i <= bytes.length - headerSeparator.length; i++) {
      var matched = true;
      for (var j = 0; j < headerSeparator.length; j++) {
        if (bytes[i + j] != headerSeparator[j]) {
          matched = false;
          break;
        }
      }
      if (matched) {
        separatorIndex = i;
        break;
      }
    }

    final headerBytes = separatorIndex >= 0
        ? bytes.sublist(0, separatorIndex)
        : bytes;
    final bodyBytes = separatorIndex >= 0
        ? bytes.sublist(separatorIndex + headerSeparator.length)
        : <int>[];
    final headerText = utf8.decode(headerBytes);
    final headerLines = headerText.split('\r\n');
    final statusCode = int.parse(headerLines.first.split(' ')[1]);
    String? contentType;
    for (final line in headerLines.skip(1)) {
      final lowerLine = line.toLowerCase();
      if (lowerLine.startsWith('content-type:')) {
        contentType = line
            .split(':')
            .sublist(1)
            .join(':')
            .trim()
            .split(';')
            .first;
        break;
      }
    }

    return _BinaryHttpResult(
      statusCode: statusCode,
      contentType: contentType,
      bodyBytes: bodyBytes,
    );
  } finally {
    await socket.close();
  }
}

void main() {
  late TestEnvironment environment;
  late WebServerService service;
  late BookRepository bookRepository;
  late BookSourceRepository bookSourceRepository;
  late RssRepository rssRepository;
  late ChapterRepository chapterRepository;
  late ChapterCacheRepository chapterCacheRepository;
  late String localCoverPath;
  late Database testDb;

  const bookUrl = 'http://api.basusan.com/novel/bD0vz6?isSearch=1';
  const sourceUrl = 'https://source-a.example';
  const rssSourceUrl = 'https://rss.example/feed.xml';

  setUp(() async {
    environment = await TestEnvironment.setup();
    testDb = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await DatabaseService.instance.recreateSchemaForTest(testDb);
    await DatabaseService.instance.setTestDatabase(testDb);
    service = WebServerService();
    bookRepository = BookRepository();
    bookSourceRepository = BookSourceRepository();
    rssRepository = RssRepository();
    chapterRepository = ChapterRepository();
    chapterCacheRepository = ChapterCacheRepository();

    localCoverPath = '${environment.docsDir.path}/cover.jpg';
    await File(localCoverPath).writeAsBytes(<int>[
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      0x00,
      0x10,
      0x4A,
      0x46,
      0x49,
      0x46,
      0x00,
      0x01,
    ]);

    await bookRepository.insertOrUpdateBook(
      Book(
        bookUrl: bookUrl,
        origin: 'http://api.basusan.com#',
        originName: '顶点小说-发现',
        name: '帝皇在上',
        author: '滚不开',
        totalChapterNum: 517,
        durChapterTitle: '第1章 三个选择',
      ),
    );
    await chapterRepository.insertOrUpdateChapter(
      BookChapter(
        bookUrl: bookUrl,
        url: 'http://api.guxinge.com/743/743261/25918.json',
        title: '第1章 三个选择',
        index: 0,
        isCached: true,
      ),
    );
    await bookSourceRepository.insertOrUpdateBookSource(
      BookSource(
        bookSourceUrl: sourceUrl,
        bookSourceName: '测试书源A',
        enabled: true,
      ),
    );
    await rssRepository.insertOrUpdateSource(
      const RssSource(
        sourceUrl: rssSourceUrl,
        sourceName: '测试订阅源A',
        enabled: true,
      ),
    );
    final cachePath = await chapterCacheRepository.getChapterCacheFilePath(
      bookUrl,
      0,
    );
    await File(cachePath).writeAsString('第1章正文缓存内容');

    final started = await service.startServer(port: 0);
    expect(started, isTrue);
  });

  tearDown(() async {
    await service.stopServer();
    DatabaseService.instance.clearTestDatabase();
    await testDb.close();
    await environment.tearDown();
  });

  test(
    'web service root redirects to bundled Vue UI instead of old portal',
    () async {
      final rootResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/'),
      );
      expect(rootResult.statusCode, 302);
      expect(rootResult.body, isEmpty);

      final vueResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/vue/'),
      );
      expect(vueResult.statusCode, 200);
      expect(vueResult.contentType, 'text/html');
      expect(vueResult.body, contains('<div id="app"></div>'));
      expect(vueResult.body, contains('./assets/index--0TpqCah.js'));

      final indexResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/index.html'),
      );
      expect(indexResult.statusCode, 302);
      expect(indexResult.body, isEmpty);
    },
  );

  test('web config exposes browser-loadable Vue module entry points', () async {
    final result = await _get(
      Uri.parse('http://127.0.0.1:${service.port}/web-config'),
    );

    expect(result.statusCode, 200);
    expect(result.contentType, 'application/json');

    final payload = jsonDecode(result.body) as Map<String, dynamic>;
    final data = payload['data'] as Map<String, dynamic>;

    expect(payload['isSuccess'], isTrue);
    expect(data['http'], 'http://127.0.0.1:${service.port}/');
    expect(data['webSocket'], 'ws://127.0.0.1:${service.port + 1}/');
    expect(data['shelf'], 'http://127.0.0.1:${service.port}/vue/');
    expect(data['reader'], 'http://127.0.0.1:${service.port}/vue/#/chapter');
    expect(
      data['bookSource'],
      'http://127.0.0.1:${service.port}/vue/#/bookSource',
    );
    expect(
      data['rssSource'],
      'http://127.0.0.1:${service.port}/vue/#/rssSource',
    );
  });

  test('fresh LAN browsers pair into only the requested Vue module', () async {
    await service.stopServer();
    final config = WebServerConfig();
    await config.initialize();
    await config.setAllowRemoteAccess(true);
    addTearDown(() => config.setAllowRemoteAccess(false));
    final provider = WebServiceProvider();
    addTearDown(provider.dispose);
    expect(await provider.startServer(port: 0), isTrue);

    final base = Uri.parse('http://127.0.0.1:${service.port}');
    for (final (entry, destination) in [
      (null, '/vue/'),
      (api_web.WebModule.shelf, '/vue/'),
      (api_web.WebModule.reader, '/vue/#/chapter'),
      (api_web.WebModule.bookSource, '/vue/#/bookSource'),
      (api_web.WebModule.rssSource, '/vue/#/rssSource'),
    ]) {
      final target = base.resolve(destination);
      final unpaired = await _get(target);
      expect(unpaired.statusCode, 403);

      final entryUri = provider.browserUri(module: entry);
      expect(entryUri.path, '/pair');
      expect(entryUri.hasFragment, isFalse);
      final pairUri = base.replace(path: entryUri.path, query: entryUri.query);
      final paired = await _get(pairUri);
      expect(paired.statusCode, 302);
      expect(paired.headers['location'], destination);
      expect(paired.headers['referrer-policy'], 'no-referrer');
      expect(paired.headers['cache-control'], 'no-store');
      final cookie = paired.headers['set-cookie'];
      expect(cookie != null, isTrue);
      expect(cookie!.contains('; HttpOnly; SameSite=Strict; Path=/'), isTrue);

      final page = await _request(
        base.resolve(paired.headers['location']!),
        cookie: cookie.split(';').first,
      );
      expect(page.statusCode, 200);
      expect(page.body, contains('<div id="app"></div>'));
    }

    for (final destination in [
      'https://example.com/',
      '//example.com/',
      '/vue/#/booksource',
      '/vue/#/rsssource',
      '/vue/?extra=1#/chapter',
      '/api/ai/config',
    ]) {
      final response = await _get(
        base.replace(
          path: '/pair',
          queryParameters: {
            'code': api_web.WebServerService().pairingCode!,
            'next': destination,
          },
        ),
      );
      expect(response.statusCode, 400, reason: destination);
      expect(response.headers['location'], isNull);
      expect(response.headers.containsKey('set-cookie'), isFalse);
    }

    final invalid = await _get(
      base.replace(path: '/pair', queryParameters: {'code': 'invalid'}),
    );
    expect(invalid.statusCode, 403);
    expect(invalid.headers.containsKey('set-cookie'), isFalse);
  });

  test('Vue index injects runtime module and WebSocket metadata', () async {
    final result = await _get(
      Uri.parse('http://127.0.0.1:${service.port}/vue/'),
    );

    expect(result.statusCode, 200);
    expect(result.contentType, 'text/html');
    expect(result.body, contains('window.LEGADO_WEB_CONFIG'));
    expect(result.body, contains('<base href="/vue/">'));
    expect(result.body, contains('#/bookSource'));
    expect(result.body, contains('#/rssSource'));
    expect(result.body, contains('ws://127.0.0.1:${service.port + 1}/'));
    expect(result.body, contains('body { font-family: -apple-system'));
  });

  test('ai source generator endpoints return JSON payloads', () async {
    if (isStoreRelease) {
      for (final (method, path) in [
        ('GET', '/api/ai/config'),
        ('POST', '/api/ai/generate'),
        ('GET', '/api/ai/multi-agent/progress'),
      ]) {
        final response = await _request(
          Uri.parse('http://127.0.0.1:${service.port}$path'),
          method: method,
        );
        expect(response.statusCode, 403);
        expect(response.contentType, 'application/json');
        expect(jsonDecode(response.body), {
          'isSuccess': false,
          'errorMsg': '请在应用内打开「AI 书源生成」，确认 AI 数据发送后再继续。',
          'data': null,
        });
      }
      return;
    }
    final configResult = await _get(
      Uri.parse('http://127.0.0.1:${service.port}/api/ai/config'),
    );
    expect(configResult.statusCode, 200);
    expect(configResult.contentType, 'application/json');
    expect(configResult.body, contains('"isSuccess":true'));
    expect(configResult.body, contains('"configured":false'));

    final testResult = await _request(
      Uri.parse('http://127.0.0.1:${service.port}/api/ai/test'),
      method: 'POST',
    );
    expect(testResult.statusCode, 400);
    expect(testResult.contentType, 'application/json');
    expect(testResult.body, contains('"isSuccess":false'));
    expect(testResult.body, contains('请先配置 API'));

    final configureResult = await _postJson(
      Uri.parse('http://127.0.0.1:${service.port}/api/ai/config'),
      {
        'apiKey': 'test-key',
        'baseUrl': 'https://example.com/v1',
        'model': 'test-model',
      },
    );
    expect(configureResult.statusCode, 200);
    expect(configureResult.contentType, 'application/json');
    expect(configureResult.body, contains('"isSuccess":true'));
    expect(configureResult.body, contains('"configured":true'));
    expect(
      configureResult.body,
      contains('"baseUrl":"https://example.com/v1"'),
    );

    final progressResult = await _get(
      Uri.parse('http://127.0.0.1:${service.port}/api/ai/multi-agent/progress'),
    );
    expect(progressResult.statusCode, 400);
    expect(progressResult.contentType, 'application/json');
    expect(progressResult.body, contains('"isSuccess":false'));
    expect(progressResult.body, contains('没有进行中的生成任务'));

    final multiAgentConfigResult = await _postJson(
      Uri.parse('http://127.0.0.1:${service.port}/api/ai/multi-agent/config'),
      {'apiKey': 'test-key', 'baseUrl': 'https://example.com/v1'},
    );
    expect(multiAgentConfigResult.statusCode, 200);
    expect(multiAgentConfigResult.contentType, 'application/json');

    final sseResult = await _openSse(
      Uri.parse('http://127.0.0.1:${service.port}/api/ai/multi-agent/progress'),
    );
    expect(sseResult.statusCode, 200);
    expect(sseResult.contentType, 'text/event-stream');
  });

  test('web import endpoints accept real example source files', () async {
    final bookSourcePayload =
        (jsonDecode(
                  await File(
                    'test/fixtures/book_sources/booksource_18.json',
                  ).readAsString(),
                )
                as List<dynamic>)
            .take(2)
            .toList();

    final bookSourceResult = await _request(
      Uri.parse('http://127.0.0.1:${service.port}/api/sources/import'),
      method: 'POST',
      requestBody: jsonEncode(bookSourcePayload),
    );
    expect(bookSourceResult.statusCode, 200);
    expect(bookSourceResult.contentType, 'application/json');
    expect(bookSourceResult.body, contains('"imported":2'));
    expect(bookSourceResult.body, contains('"failed":0'));

    final importedBookSources = await _get(
      Uri.parse('http://127.0.0.1:${service.port}/getBookSources'),
    );
    expect(importedBookSources.body, contains('69书吧'));

    final rssPayload =
        (jsonDecode(await File('test/fixtures/rss_48.json').readAsString())
                as List<dynamic>)
            .take(2)
            .toList();

    final rssResult = await _request(
      Uri.parse('http://127.0.0.1:${service.port}/api/rss/sources'),
      method: 'POST',
      requestBody: jsonEncode(rssPayload),
    );
    expect(rssResult.statusCode, 200);
    expect(rssResult.contentType, 'application/json');
    expect(rssResult.body, contains('"count":2'));

    final importedRssSources = await _get(
      Uri.parse('http://127.0.0.1:${service.port}/getRssSources'),
    );
    expect(importedRssSources.body, contains('MissAV'));
  });

  test(
    'reading progress endpoint returns JSON instead of HTML fallback',
    () async {
      final result = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/api/reading/progress'),
      );

      expect(result.statusCode, 400);
      expect(result.contentType, 'application/json');
      expect(result.body, contains('"isSuccess":false'));
      expect(result.body, contains('bookUrl'));
      expect(result.body, isNot(contains('<!DOCTYPE html>')));
    },
  );

  test(
    'chapter cache status endpoint returns JSON instead of HTML fallback',
    () async {
      final result = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/api/chapters/cache/status'),
      );

      expect(result.statusCode, 400);
      expect(result.contentType, 'application/json');
      expect(result.body, contains('"isSuccess":false'));
      expect(result.body, contains('bookUrl'));
      expect(result.body, isNot(contains('<!DOCTYPE html>')));
    },
  );

  test(
    'legacy bookshelf routes return JSON payloads expected by Vue UI',
    () async {
      final shelfResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getBookshelf'),
      );
      expect(shelfResult.statusCode, 200);
      expect(shelfResult.contentType, 'application/json');
      expect(shelfResult.body, contains('"bookUrl":"$bookUrl"'));
      expect(shelfResult.body, contains('"totalChapterNum":517'));
      expect(shelfResult.body, isNot(contains('"book_url"')));

      final configResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getReadConfig'),
      );
      expect(configResult.statusCode, 200);
      expect(configResult.contentType, 'application/json');

      final configJson = jsonDecode(configResult.body) as Map<String, dynamic>;
      expect(configJson['isSuccess'], isTrue);
      expect(configJson['data'], isA<String>());
      expect(configJson['data'], contains('fontSize'));
    },
  );

  test(
    'legacy saveBookProgress writes and reads camelCase progress fields',
    () async {
      final writeResult = await _postJson(
        Uri.parse('http://127.0.0.1:${service.port}/saveBookProgress'),
        {
          'bookUrl': bookUrl,
          'durChapterIndex': 1,
          'durChapterPos': 222,
          'durChapterTitle': '第2章 分封',
        },
      );

      expect(writeResult.statusCode, 200);
      expect(writeResult.contentType, 'application/json');
      expect(writeResult.body, contains('"durChapterIndex":1'));
      expect(writeResult.body, contains('"durChapterPos":222'));

      final shelfResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getBookshelf'),
      );
      final shelfJson = jsonDecode(shelfResult.body) as Map<String, dynamic>;
      final books = shelfJson['data'] as List<dynamic>;
      final book = books.cast<Map<String, dynamic>>().firstWhere(
        (item) => item['bookUrl'] == bookUrl,
      );

      expect(book['durChapterIndex'], 1);
      expect(book['durChapterPos'], 222);
      expect(book['durChapterTitle'], '第2章 分封');
    },
  );

  test(
    'legacy saveReadConfig persists and returns stringified read config',
    () async {
      final beforeResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getReadConfig'),
      );
      final beforeJson = jsonDecode(beforeResult.body) as Map<String, dynamic>;
      final beforeData =
          jsonDecode(beforeJson['data'] as String) as Map<String, dynamic>;

      final originalFontSize = beforeData['fontSize'] as int? ?? 18;
      final updatedFontSize = originalFontSize == 19 ? 20 : 19;

      final writeResult = await _postJson(
        Uri.parse('http://127.0.0.1:${service.port}/saveReadConfig'),
        {'fontSize': updatedFontSize},
      );
      expect(writeResult.statusCode, 200);
      expect(writeResult.body, contains('"updatedKeys":["fontSize"]'));

      final afterResult = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getReadConfig'),
      );
      final afterJson = jsonDecode(afterResult.body) as Map<String, dynamic>;
      final afterData =
          jsonDecode(afterJson['data'] as String) as Map<String, dynamic>;

      expect(afterData['fontSize'], updatedFontSize);
      expect(afterData['pageMode'], beforeData['pageMode']);
    },
  );

  test('legacy getBookContent returns cached chapter text', () async {
    final result = await _get(
      Uri.parse(
        'http://127.0.0.1:${service.port}/getBookContent?url=${Uri.encodeComponent(bookUrl)}&index=0',
      ),
    );

    expect(result.statusCode, 200);
    expect(result.contentType, 'application/json');
    expect(result.body, contains('"isSuccess":true'));
    expect(result.body, contains('第1章正文缓存内容'));
  });

  test('legacy cover route returns image bytes for local file path', () async {
    final result = await _getBytes(
      Uri.parse(
        'http://127.0.0.1:${service.port}/cover?path=${Uri.encodeComponent(localCoverPath)}',
      ),
    );

    expect(result.statusCode, 200);
    expect(result.contentType, 'image/jpeg');
    expect(result.bodyBytes, isNotEmpty);
    expect(result.bodyBytes.take(3).toList(), <int>[0xFF, 0xD8, 0xFF]);
  });

  test(
    'legacy book source routes return and mutate camelCase source payloads',
    () async {
      final listBefore = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getBookSources'),
      );
      expect(listBefore.statusCode, 200);
      expect(listBefore.contentType, 'application/json');
      expect(listBefore.body, contains('"bookSourceUrl":"$sourceUrl"'));
      expect(listBefore.body, contains('"bookSourceName":"测试书源A"'));
      expect(listBefore.body, isNot(contains('"book_source_url"')));

      final saveResult = await _postJson(
        Uri.parse('http://127.0.0.1:${service.port}/saveBookSource'),
        {
          'bookSourceUrl': 'https://source-b.example',
          'bookSourceName': '测试书源B',
          'enabled': 1,
        },
      );
      expect(saveResult.statusCode, 200);
      expect(saveResult.body, contains('"message":"书源已保存"'));

      final listAfter = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getBookSources'),
      );
      expect(
        listAfter.body,
        contains('"bookSourceUrl":"https://source-b.example"'),
      );
      expect(listAfter.body, contains('"bookSourceName":"测试书源B"'));

      final deleteResult = await _postJson(
        Uri.parse('http://127.0.0.1:${service.port}/deleteBookSources'),
        <String, dynamic>{'bookSourceUrl': 'https://source-b.example'},
      );
      expect(deleteResult.statusCode, 200);
      expect(deleteResult.body, contains('"deleted":1'));

      final listFinal = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getBookSources'),
      );
      expect(
        listFinal.body.contains('"bookSourceUrl":"https://source-b.example"'),
        isFalse,
      );
    },
  );

  test(
    'legacy rss source routes return and mutate camelCase source payloads',
    () async {
      final listBefore = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getRssSources'),
      );
      expect(listBefore.statusCode, 200);
      expect(listBefore.contentType, 'application/json');
      expect(listBefore.body, contains('"sourceUrl":"$rssSourceUrl"'));
      expect(listBefore.body, contains('"sourceName":"测试订阅源A"'));
      expect(listBefore.body, isNot(contains('"source_url"')));

      final saveResult = await _postJson(
        Uri.parse('http://127.0.0.1:${service.port}/saveRssSource'),
        {
          'sourceUrl': 'https://rss-b.example/feed.xml',
          'sourceName': '测试订阅源B',
          'enabled': 1,
        },
      );
      expect(saveResult.statusCode, 200);
      expect(
        saveResult.body,
        contains('"sourceUrls":["https://rss-b.example/feed.xml"]'),
      );

      final listAfter = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getRssSources'),
      );
      expect(
        listAfter.body,
        contains('"sourceUrl":"https://rss-b.example/feed.xml"'),
      );
      expect(listAfter.body, contains('"sourceName":"测试订阅源B"'));

      final deleteResult = await _postJson(
        Uri.parse('http://127.0.0.1:${service.port}/deleteRssSources'),
        <String, dynamic>{'sourceUrl': 'https://rss-b.example/feed.xml'},
      );
      expect(deleteResult.statusCode, 200);
      expect(deleteResult.body, contains('"deleted":1'));

      final listFinal = await _get(
        Uri.parse('http://127.0.0.1:${service.port}/getRssSources'),
      );
      expect(
        listFinal.body.contains('"sourceUrl":"https://rss-b.example/feed.xml"'),
        isFalse,
      );
    },
  );
}
