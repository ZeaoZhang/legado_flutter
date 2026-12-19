import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/analyze_url.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AnalyzeUrl response type option', () {
    test('exposes raw non-empty type and response-byte predicate', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: 'data:bookId;base64,MTAwMDE=,{"type":"X-QD"}',
        baseUrl: 'https://example.com',
      );

      await analyzeUrl.init();

      expect(analyzeUrl.getUrl(), equals('data:bookId;base64,MTAwMDE='));
      expect(analyzeUrl.getType(), equals('X-QD'));
      expect(analyzeUrl.hasResponseType(), isTrue);
    });

    test('does not mark absent type as response-byte mode', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: 'data:bookId;base64,MTAwMDE=',
        baseUrl: 'https://example.com',
      );

      await analyzeUrl.init();

      expect(analyzeUrl.getType(), isNull);
      expect(analyzeUrl.hasResponseType(), isFalse);
    });

    test('keeps json form xml request content-type behavior', () async {
      final analyzeUrl = AnalyzeUrl(
        originalUrl: 'https://example.com/api,{"type":"json"}',
        baseUrl: 'https://example.com',
      );

      await analyzeUrl.init();

      expect(analyzeUrl.getType(), equals('json'));
      expect(analyzeUrl.hasResponseType(), isTrue);
      expect(
        analyzeUrl.getHeaders(),
        containsPair('Content-Type', 'application/json'),
      );
    });
  });
}
