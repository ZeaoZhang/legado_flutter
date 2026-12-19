import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/apis/network/http_client.dart' as legado;

class _RecordingAdapter implements HttpClientAdapter {
  final headers = <Map<String, dynamic>>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    headers.add(Map.from(options.headers));
    return ResponseBody.fromString('ok', 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late CookieManager manager;
  late _RecordingAdapter adapter;
  late legado.HttpClient client;

  setUp(() async {
    manager = CookieManager();
    await manager.initialize();
    await manager.clearAll();
    await manager.saveCookieData([
      CookieData(
        name: 'sid',
        value: 'root',
        domain: 'login.request.test',
        secure: true,
      ),
      CookieData(
        name: 'sid',
        value: 'account',
        domain: 'login.request.test',
        path: '/account',
        secure: true,
        httpOnly: true,
      ),
    ]);
    adapter = _RecordingAdapter();
    client = legado.HttpClient(dio: Dio()..httpClientAdapter = adapter);
  });

  test('关闭自动保存仍发送已登录凭据，保留同名不同路径 Cookie', () async {
    await client.request(
      url: 'https://login.request.test/account/book',
      enableCookieJar: false,
      headers: {'Cookie': 'custom=value'},
    );
    expect(
      adapter.headers.single['Cookie'],
      'sid=account; sid=root; custom=value',
    );
  });

  test('显式登录头优先于已保存 Cookie', () async {
    await client.request(
      url: 'https://login.request.test/account/book',
      headers: {'Cookie': 'sid=explicit; custom=value'},
    );
    expect(adapter.headers.single['Cookie'], 'sid=explicit; custom=value');
  });

  test('遵守 Secure、域名和路径，退出后不再发送', () async {
    for (final url in [
      'http://login.request.test/account',
      'https://other.request.test/account',
    ]) {
      await client.request(url: url);
      expect(adapter.headers.last['Cookie'], isNull);
    }
    await client.request(url: 'https://login.request.test/');
    expect(adapter.headers.last['Cookie'], 'sid=root');
    await manager.clearCookiesForDomain('login.request.test');
    await client.request(url: 'https://login.request.test/account');
    expect(adapter.headers.last['Cookie'], isNull);
  });
}
