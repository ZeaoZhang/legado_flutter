import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/http_client.dart' as legado;

class _StatusSequenceAdapter implements HttpClientAdapter {
  _StatusSequenceAdapter(this.statuses, {this.mitigated, this.responseBody});

  final List<int> statuses;
  final String? mitigated;
  final ResponseBody? responseBody;
  var requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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
  void close({bool force = false}) {}
}

void main() {
  test('decodes HTML whose Content-Type declares GB2312', () async {
    const html = '<html><title>推书网</title><a>玄幻小说</a></html>';
    final adapter = _StatusSequenceAdapter(
      [200],
      responseBody: ResponseBody.fromBytes(
        // Fixed GB2312 wire bytes, independent of the decoder under test.
        [
          ...'<html><title>'.codeUnits,
          0xcd, 0xc6, 0xca, 0xe9, 0xcd, 0xf8,
          ...'</title><a>'.codeUnits,
          0xd0, 0xfe, 0xbb, 0xc3, 0xd0, 0xa1, 0xcb, 0xb5,
          ...'</a></html>'.codeUnits,
        ],
        200,
        headers: {Headers.contentTypeHeader: ['text/html; charset=gb2312']},
      ),
    );
    final client = legado.HttpClient(dio: Dio()..httpClientAdapter = adapter);

    final response = await client.request(url: 'https://example.com/class/1_1.html');

    expect(response.data, html);
  });

  group('HttpClient source status retries', () {
    test('returns a Cloudflare challenge after one transport request', () async {
      final adapter = _StatusSequenceAdapter([503, 200], mitigated: 'challenge');
      final client = legado.HttpClient(dio: Dio()..httpClientAdapter = adapter);

      final response = await client.request(
        url: 'https://example.com/search',
        statusRetries: 2,
      );

      expect(response.statusCode, 503);
      expect(response.data, 'body-0');
      expect(adapter.requestCount, 1);
    });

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
