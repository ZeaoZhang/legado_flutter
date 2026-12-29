import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart' as legado;
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/models/settings/network_settings.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StatusSequenceAdapter implements HttpClientAdapter {
  _StatusSequenceAdapter(this.statuses, {this.mitigated, this.responseBody});

  final List<int> statuses;
  final String? mitigated;
  final ResponseBody? responseBody;
  var requestCount = 0;
  var closed = false;
  String? lastUserAgent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (closed) throw StateError('Adapter is closed');
    lastUserAgent = options.headers['User-Agent'] as String?;
    final index = requestCount++;
    if (responseBody case final body?) return body;
    final status =
        statuses[index < statuses.length ? index : statuses.length - 1];
    return ResponseBody.fromString(
      'body-$index',
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['text/plain; charset=utf-8'],
        if (index == 0 && mitigated != null) 'cf-mitigated': [mitigated!],
      },
    );
  }

  @override
  void close({bool force = false}) => closed = true;
}

void main() {
  test('请求直接采用已保存的网络设置，保留书源自己的浏览器标识', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsService(await SharedPreferences.getInstance());
    final adapter = _StatusSequenceAdapter([200]);
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final client = legado.HttpClient(dio: dio);
    Future<String?> request({String? sourceAgent}) async {
      final response = await client.request(
        url: 'https://example.invalid/reader',
        headers: {if (sourceAgent != null) 'User-Agent': sourceAgent},
      );
      return response.requestOptions.headers['User-Agent'] as String?;
    }

    Future<void> save(String agent) async {
      final config = AppConfig.defaults().copyWith(
        network: NetworkSettings(userAgent: agent, forceWebView: true),
      );
      expect(await settings.saveConfig(config), isTrue);
    }

    await save(' Reader/1 ');
    expect(await request(), 'Reader/1');
    await save('Reader/2');
    expect(await request(), 'Reader/2');
    expect(await client.isUrlReachable('https://example.invalid/'), isTrue);
    expect(adapter.lastUserAgent, 'Reader/2');
    expect(await request(sourceAgent: 'Source/1'), 'Source/1');
    expect(await request(sourceAgent: 'null'), isNull);
    await save('');
    expect(await request(), const NetworkSettings().userAgent);
  });

  test(
    'a request does not close the adapter borrowed from the base Dio',
    () async {
      final adapter = _StatusSequenceAdapter([200]);
      final client = legado.HttpClient(dio: Dio()..httpClientAdapter = adapter);
      addTearDown(client.dispose);

      for (var i = 0; i < 2; i++) {
        final response = await client.request(url: 'http://127.0.0.1/reader');
        expect(response.data, 'body-$i');
      }
      expect(adapter.closed, isFalse);
    },
  );

  test('decodes HTML whose Content-Type declares GB2312', () async {
    const html = '<html><title>推书网</title><a>玄幻小说</a></html>';
    final adapter = _StatusSequenceAdapter(
      [200],
      responseBody: ResponseBody.fromBytes(
        // Fixed GB2312 wire bytes, independent of the decoder under test.
        [
          ...'<html><title>'.codeUnits,
          0xcd,
          0xc6,
          0xca,
          0xe9,
          0xcd,
          0xf8,
          ...'</title><a>'.codeUnits,
          0xd0,
          0xfe,
          0xbb,
          0xc3,
          0xd0,
          0xa1,
          0xcb,
          0xb5,
          ...'</a></html>'.codeUnits,
        ],
        200,
        headers: {
          Headers.contentTypeHeader: ['text/html; charset=gb2312'],
        },
      ),
    );
    final client = legado.HttpClient(dio: Dio()..httpClientAdapter = adapter);

    final response = await client.request(
      url: 'https://example.com/class/1_1.html',
    );

    expect(response.data, html);
  });

  group('HttpClient source status retries', () {
    test(
      'returns a Cloudflare challenge after one transport request',
      () async {
        final adapter = _StatusSequenceAdapter([
          503,
          200,
        ], mitigated: 'challenge');
        final client = legado.HttpClient(
          dio: Dio()..httpClientAdapter = adapter,
        );

        final response = await client.request(
          url: 'https://example.com/search',
          statusRetries: 2,
        );

        expect(response.statusCode, 503);
        expect(response.data, 'body-0');
        expect(adapter.requestCount, 1);
      },
    );

    test(
      'retries non-success HTTP status up to the configured extra count',
      () async {
        final adapter = _StatusSequenceAdapter([503, 200]);
        final client = legado.HttpClient(
          dio: Dio()..httpClientAdapter = adapter,
        );
        final response = await client.request(
          url: 'https://example.com/search',
          timeout: const Duration(seconds: 3),
          statusRetries: 1,
        );

        expect(response.statusCode, 200);
        expect(response.data, 'body-1');
        expect(adapter.requestCount, 2);
      },
    );

    test(
      'stops after retry count even when status remains unsuccessful',
      () async {
        final adapter = _StatusSequenceAdapter([503]);
        final client = legado.HttpClient(
          dio: Dio()..httpClientAdapter = adapter,
        );
        final response = await client.request(
          url: 'https://example.com/search',
          timeout: const Duration(seconds: 3),
          statusRetries: 2,
        );

        expect(response.statusCode, 503);
        expect(adapter.requestCount, 3);
      },
    );
  });
}
