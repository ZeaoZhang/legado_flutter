import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/rss/rss_article_reader_page.dart';

void main() {
  test('resolveRssReaderMaxWidth caps wide reader line length', () {
    expect(resolveRssReaderMaxWidth(390), 390);
    expect(resolveRssReaderMaxWidth(840), 760);
    expect(resolveRssReaderMaxWidth(1400), 760);
  });

  test('isRssOfflineError recognizes network lookup failures', () {
    expect(isRssOfflineError(const SocketException('Failed host lookup')), isTrue);
    expect(
      isRssOfflineError(
        DioException(
          requestOptions: RequestOptions(path: 'https://example.com'),
          type: DioExceptionType.connectionError,
        ),
      ),
      isTrue,
    );
    expect(isRssOfflineError(StateError('parser failed')), isFalse);
  });
}
