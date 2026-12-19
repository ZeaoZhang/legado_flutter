import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/request_sequencer.dart';

void main() {
  group('RequestSequencer', () {
    late RequestSequencer sequencer;

    setUp(() {
      sequencer = RequestSequencer();
      sequencer.clearHistory();
    });

    tearDown(() {
      sequencer.clearHistory();
    });

    test('首次访问不带 Referer 并记录历史', () {
      final referer = sequencer.getReferer('https://example.com/index.html');

      expect(referer, isNull);
      expect(
        sequencer.getHistory(),
        equals(['https://example.com/index.html']),
      );
    });

    test('同域名导航使用上一个 URL 作为 Referer', () {
      sequencer.getReferer('https://example.com/index.html');

      final referer = sequencer.getReferer('https://example.com/chapter/1');

      expect(referer, equals('https://example.com/index.html'));
    });

    test('跨域页面导航不带 Referer，跨域资源请求保留来源页', () {
      sequencer.getReferer('https://site-a.example/book');

      final pageReferer = sequencer.getReferer('https://site-b.example/home');
      final resourceReferer = sequencer.getReferer(
        'https://cdn.example/app.css',
      );

      expect(pageReferer, isNull);
      expect(resourceReferer, equals('https://site-b.example/home'));
    });

    test('历史最多保留最近十条 URL', () {
      for (var i = 0; i < 12; i++) {
        sequencer.getReferer('https://example.com/$i');
      }

      final history = sequencer.getHistory();
      expect(history, hasLength(10));
      expect(history.first, equals('https://example.com/2'));
      expect(history.last, equals('https://example.com/11'));
    });

    test('clearHistory 清空 referer 状态', () {
      sequencer.getReferer('https://example.com/first');
      sequencer.clearHistory();

      expect(sequencer.getHistory(), isEmpty);
      expect(sequencer.getReferer('https://example.com/second'), isNull);
    });
  });
}
