import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gbk_codec/gbk_codec.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';

void main() {
  group('NetworkStrResponse', () {
    test('fromResponse keeps normal UTF-8 decoding by default', () {
      final response = Response<Uint8List>(
        requestOptions: RequestOptions(path: 'https://example.com/text'),
        statusCode: 200,
        data: Uint8List.fromList(utf8.encode('hello 中文')),
        headers: Headers.fromMap({
          'content-type': ['text/plain; charset=utf-8'],
        }),
      );

      final strResponse = NetworkStrResponse.fromResponse(response);

      expect(strResponse.body, equals('hello 中文'));
    });

    test('fromResponse keeps normal charset decoding by default', () {
      const text = '第一章 测试标题';
      final response = Response<Uint8List>(
        requestOptions: RequestOptions(path: 'https://example.com/gbk'),
        statusCode: 200,
        data: Uint8List.fromList(gbk_bytes.encode(text)),
        headers: Headers.fromMap({
          'content-type': ['text/plain; charset=gbk'],
        }),
      );

      final strResponse = NetworkStrResponse.fromResponse(response);

      expect(strResponse.body, equals(text));
    });

    test('fromResponse can encode response bytes as lowercase hex', () {
      final response = Response<Uint8List>(
        requestOptions: RequestOptions(path: 'https://example.com/binary'),
        statusCode: 200,
        data: Uint8List.fromList([0xff, 0x00, 0x10, 0xab]),
      );

      final strResponse = NetworkStrResponse.fromResponse(
        response,
        encodeBytesAsHex: true,
      );

      expect(strResponse.body, equals('ff0010ab'));
    });
  });

  group('HttpClient', () {
    test('request can explicitly retain non-UTF8 response bytes', () async {
      const url = 'https://example.com/bytes';
      final dio = Dio();
      final adapter = DioAdapter(dio: dio);
      adapter.onGet(
        url,
        (server) =>
            server.reply(200, Uint8List.fromList([0xff, 0x00, 0x10, 0xab])),
      );

      final response = await HttpClient(
        dio: dio,
      ).request(url: url, retainRawResponseBytes: true);

      expect(response.data, isA<List<int>>());
      expect(response.data, equals([0xff, 0x00, 0x10, 0xab]));
    });
  });
}
