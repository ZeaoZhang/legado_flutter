import 'dart:io' as io;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/models/book_source.dart';

/// Allow real HTTP for local loopback tests.
class _AllowRealHttpOverrides extends io.HttpOverrides {}

class _DefaultHttpOverrides extends io.HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('200 with empty body throws BookSourceNetworkException', () async {
    final previousOverrides = io.HttpOverrides.current;
    io.HttpOverrides.global = _AllowRealHttpOverrides();
    addTearDown(() =>
        io.HttpOverrides.global = previousOverrides ?? _DefaultHttpOverrides());

    final server = await io.HttpServer.bind(
      io.InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() async => server.close(force: true));

    final baseUrl = 'http://${server.address.host}:${server.port}';

    server.listen((request) {
      request.response
        ..statusCode = 200
        ..headers.contentType = io.ContentType.html
        ..close(); // empty body
    });

    final source = BookSource(
      bookSourceUrl: baseUrl,
      bookSourceName: 'EmptyTest',
      searchUrl: '$baseUrl/search?q={{key}}',
      enabledCookieJar: false,
    );

    final engine = BookSourceEngine();

    try {
      await engine.searchBooks(source, 'test');
      fail('Expected BookSourceNetworkException');
    } on BookSourceNetworkException catch (e) {
      expect(e.message, '搜索响应为空');
      expect(e.statusCode, 200);
      expect(e.requestUrl, isNotEmpty);
    }
  });
}