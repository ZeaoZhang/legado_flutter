import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

class _HttpResult {
  const _HttpResult({
    required this.statusCode,
    required this.contentType,
    required this.body,
  });

  final int statusCode;
  final String? contentType;
  final String body;
}

Future<_HttpResult> _get(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    return _HttpResult(
      statusCode: response.statusCode,
      contentType: response.headers.contentType?.mimeType,
      body: body,
    );
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> _waitForJson(
  String url, {
  Duration timeout = const Duration(seconds: 20),
  Duration interval = const Duration(milliseconds: 400),
}) async {
  final endTime = DateTime.now().add(timeout);
  Object? lastError;

  while (DateTime.now().isBefore(endTime)) {
    try {
      final result = await _get(url);
      if (result.contentType == 'application/json') {
        return jsonDecode(result.body) as Map<String, dynamic>;
      }
      lastError = 'unexpected content-type: ${result.contentType}';
    } catch (error) {
      lastError = error;
    }
    await Future<void>.delayed(interval);
  }

  throw StateError('Timed out waiting for JSON at $url, lastError=$lastError');
}

Future<void> _waitForServerDown(
  String url, {
  Duration timeout = const Duration(seconds: 10),
  Duration interval = const Duration(milliseconds: 300),
}) async {
  final endTime = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(endTime)) {
    try {
      await _get(url);
    } catch (_) {
      return;
    }
    await Future<void>.delayed(interval);
  }
  throw StateError('Timed out waiting for server to stop: $url');
}

Future<void> _waitForAfterRootAttached(
  FlutterDriver driver,
  SerializableFinder finder, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final deadline = DateTime.now().add(timeout);
  Object? lastError;

  while (DateTime.now().isBefore(deadline)) {
    try {
      await driver.waitFor(finder, timeout: const Duration(seconds: 5));
      return;
    } catch (error) {
      lastError = error;
      if (!error.toString().contains('No root widget is attached')) {
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  throw StateError('Timed out waiting for root widget: $lastError');
}

void main() {
  late FlutterDriver driver;

  setUpAll(() async {
    driver = await FlutterDriver.connect();
  });

  tearDownAll(() async {
    await driver.close();
  });

  test('web service toggle serves JSON API endpoints', () async {
    final toggle = find.byValueKey('web-service-enabled-switch');

    await _waitForAfterRootAttached(driver, toggle);
    await driver.tap(toggle);

    final health = await _waitForJson(
      'http://127.0.0.1:1122/api/system/health',
    );
    expect(health['isSuccess'], isTrue);
    expect(
      (health['data'] as Map<String, dynamic>)['status'],
      equals('healthy'),
    );

    final books = await _waitForJson('http://127.0.0.1:1122/api/books');
    expect(books['isSuccess'], isTrue);
    final data = books['data'] as List<dynamic>;
    expect(data, isNotEmpty);

    final book = data.first as Map<String, dynamic>;
    final bookUrl = book['book_url'] as String;
    final encodedBookUrl = Uri.encodeComponent(bookUrl);

    final progress = await _get(
      'http://127.0.0.1:1122/api/reading/progress?bookUrl=$encodedBookUrl',
    );
    expect(progress.statusCode, 200);
    expect(progress.contentType, 'application/json');
    expect(progress.body, isNot(contains('<!DOCTYPE html>')));
    expect(
      (jsonDecode(progress.body) as Map<String, dynamic>)['isSuccess'],
      isTrue,
    );

    final cacheStatus = await _get(
      'http://127.0.0.1:1122/api/chapters/cache/status?bookUrl=$encodedBookUrl',
    );
    expect(cacheStatus.statusCode, 200);
    expect(cacheStatus.contentType, 'application/json');
    expect(cacheStatus.body, isNot(contains('<!DOCTYPE html>')));

    final cacheJson = jsonDecode(cacheStatus.body) as Map<String, dynamic>;
    expect(cacheJson['isSuccess'], isTrue);
    expect(
      (cacheJson['data'] as Map<String, dynamic>)['cached'],
      greaterThanOrEqualTo(0),
    );

    await driver.tap(toggle);
    await _waitForServerDown('http://127.0.0.1:1122/api/system/health');
  });
}
