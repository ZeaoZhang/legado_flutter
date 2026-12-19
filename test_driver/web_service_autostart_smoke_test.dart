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

Future<_HttpResult> _getWithoutRedirects(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    request.followRedirects = false;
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

Future<_HttpResult> _waitForHttp(
  String url, {
  Duration timeout = const Duration(seconds: 30),
  Duration interval = const Duration(milliseconds: 300),
}) async {
  final end = DateTime.now().add(timeout);
  Object? lastError;

  while (DateTime.now().isBefore(end)) {
    try {
      return await _get(url);
    } catch (error) {
      lastError = error;
    }
    await Future<void>.delayed(interval);
  }

  throw StateError('Timed out waiting for $url, lastError=$lastError');
}

void main() {
  late FlutterDriver driver;

  setUpAll(() async {
    driver = await FlutterDriver.connect();
  });

  tearDownAll(() async {
    await driver.close();
  });

  test('E2E autostart exposes local web UI and health endpoint', () async {
    final health = await _waitForHttp(
      'http://127.0.0.1:1122/api/system/health',
    );
    expect(health.statusCode, 200);
    expect(health.contentType, 'application/json');
    expect(health.body, contains('"isSuccess":true'));

    final root = await _getWithoutRedirects('http://127.0.0.1:1122/');
    expect(root.statusCode, 302);

    final vue = await _waitForHttp('http://127.0.0.1:1122/vue/');
    expect(vue.statusCode, 200);
    expect(vue.contentType, 'text/html');
    expect(vue.body, contains('<div id="app"></div>'));
  });
}
