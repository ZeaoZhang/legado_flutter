import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/media/media_type_detector.dart';

void main() {
  group('MediaTypeDetector extension detection', () {
    test('detects video and audio URLs without making HEAD requests', () async {
      final adapter = _FakeHeadAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final detector = MediaTypeDetector(dio: dio);

      expect(
        detector.detectFromExtension('https://example.com/movie.MP4?token=1'),
        MediaContentType.video,
      );
      expect(
        detector.detectFromExtension('https://example.com/live/index.m3u8'),
        MediaContentType.video,
      );
      expect(
        detector.detectFromExtension('https://example.com/audio/book.OPUS#p'),
        MediaContentType.audio,
      );
      expect(
        detector.detectFromExtension('https://example.com/chapter/123'),
        MediaContentType.unknown,
      );

      expect(
        await detector.detect('https://example.com/movie.mp4?token=1'),
        MediaContentType.video,
      );
      expect(
        await detector.detect('https://example.com/audio/book.mp3'),
        MediaContentType.audio,
      );
      expect(adapter.requests, isEmpty);
    });
  });

  group('MediaTypeDetector HEAD fallback', () {
    test('parses HEAD content type and forwards request headers', () async {
      final adapter = _FakeHeadAdapter(
        contentTypes: {'https://example.com/play': 'video/mp4; charset=utf-8'},
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final detector = MediaTypeDetector(dio: dio);

      final result = await detector.detect(
        'https://example.com/play',
        headers: const {'Referer': 'https://reader.example'},
        timeout: const Duration(milliseconds: 250),
      );

      expect(result, MediaContentType.video);
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.method, 'HEAD');
      expect(
        adapter.requests.single.headers['Referer'],
        'https://reader.example',
      );
      expect(
        adapter.requests.single.sendTimeout,
        const Duration(milliseconds: 250),
      );
      expect(
        adapter.requests.single.receiveTimeout,
        const Duration(milliseconds: 250),
      );
    });

    test(
      'recognizes text, audio, HLS, DASH, and unknown content types',
      () async {
        final adapter = _FakeHeadAdapter(
          contentTypes: {
            'https://example.com/article': 'text/html',
            'https://example.com/stream': 'audio/aac',
            'https://example.com/hls': 'application/x-mpegURL',
            'https://example.com/dash': 'application/dash+xml',
            'https://example.com/blob': 'application/octet-stream',
            'https://example.com/missing': null,
          },
        );
        final dio = Dio()..httpClientAdapter = adapter;
        final detector = MediaTypeDetector(dio: dio);

        expect(
          await detector.detect('https://example.com/article'),
          MediaContentType.text,
        );
        expect(
          await detector.detect('https://example.com/stream'),
          MediaContentType.audio,
        );
        expect(
          await detector.detect('https://example.com/hls'),
          MediaContentType.video,
        );
        expect(
          await detector.detect('https://example.com/dash'),
          MediaContentType.video,
        );
        expect(
          await detector.detect('https://example.com/blob'),
          MediaContentType.unknown,
        );
        expect(
          await detector.detect('https://example.com/missing'),
          MediaContentType.unknown,
        );
      },
    );

    test('caches HEAD results until clearCache is called', () async {
      final adapter = _FakeHeadAdapter(
        contentTypes: {'https://example.com/probe': 'audio/mpeg'},
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final detector = MediaTypeDetector(dio: dio);

      expect(
        await detector.detect('https://example.com/probe'),
        MediaContentType.audio,
      );
      expect(
        await detector.detect('https://example.com/probe'),
        MediaContentType.audio,
      );
      expect(adapter.requests, hasLength(1));

      detector.clearCache();
      expect(
        await detector.detect('https://example.com/probe'),
        MediaContentType.audio,
      );
      expect(adapter.requests, hasLength(2));
    });

    test('does not cache Dio failures so a later retry can succeed', () async {
      final adapter = _FakeHeadAdapter(
        failuresBeforeSuccess: {'https://example.com/retry': 1},
        contentTypes: {'https://example.com/retry': 'audio/ogg'},
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final detector = MediaTypeDetector(dio: dio);

      expect(
        await detector.detect('https://example.com/retry'),
        MediaContentType.unknown,
      );
      expect(
        await detector.detect('https://example.com/retry'),
        MediaContentType.audio,
      );
      expect(adapter.requests, hasLength(2));
    });
  });
}

ResponseBody _headResponse(String? contentType) {
  final headers = <String, List<String>>{};
  if (contentType != null) {
    headers[Headers.contentTypeHeader] = [contentType];
  }
  return ResponseBody.fromString('', 200, headers: headers);
}

class _FakeHeadAdapter implements HttpClientAdapter {
  _FakeHeadAdapter({
    Map<String, String?>? contentTypes,
    Map<String, int>? failuresBeforeSuccess,
  }) : contentTypes = contentTypes ?? <String, String?>{},
       failuresBeforeSuccess = failuresBeforeSuccess ?? <String, int>{};

  final Map<String, String?> contentTypes;
  final Map<String, int> failuresBeforeSuccess;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    final remainingFailures =
        failuresBeforeSuccess[options.uri.toString()] ?? 0;
    if (remainingFailures > 0) {
      failuresBeforeSuccess[options.uri.toString()] = remainingFailures - 1;
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'offline',
      );
    }

    return _headResponse(contentTypes[options.uri.toString()]);
  }

  @override
  void close({bool force = false}) {}
}
