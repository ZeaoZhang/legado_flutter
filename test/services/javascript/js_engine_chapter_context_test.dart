@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/javascript_exceptions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JavaScript chapter context compatibility', () {
    late JsEngine jsEngine;

    setUp(() async {
      jsEngine = JsEngine.create();
      await jsEngine.initialize();
    });

    tearDown(() {
      jsEngine.dispose();
    });

    test(
      'toNumChapter reads the full chapter number before digits in the subtitle',
      () async {
        final result = await jsEngine.evaluateWithContext(
          "JSON.stringify([java.toNumChapter('第一百零二章 夜雨 3'),java.toNumChapter('第十一章'),java.toNumChapter('第17章')])",
          context: {},
        );
        expect(result, ['102', '11', '17']);
      },
    );

    test('chapter time formatting honors UTC offsets', () async {
      final result = await jsEngine.evaluateWithContext(
        "java.timeFormatUTC(1640000000000, 'yyyy-MM-dd HH:mm', 28800000)",
        context: {},
      );
      expect(result, '2021-12-20 19:33');
    });

    test(
      'chapter boolean getter calls are normalized without breaking property access',
      () async {
        final result = await jsEngine.evaluateWithContext(
          'JSON.stringify([chapter.isVip(), chapter.isVip, chapter.isPay(), chapter.isPay, chapter.isVolume(), chapter.isVolume, chapter.isCached(), chapter.isCached])',
          context: {
            'chapter': {
              'isVip': false,
              'isPay': true,
              'isVolume': false,
              'isCached': true,
            },
          },
        );

        expect(result, [false, false, true, true, false, false, true, true]);
      },
    );

    test('normalizer ignores strings and comments', () async {
      final result = await jsEngine.evaluateWithContext(
        '''
        var literal = 'chapter.isVip()';
        var quoted = "chapter.isPay()";
        var templated = `chapter.isVip()`;
        // chapter.isPay()
        var block = 'chapter.isVolume()'; /* chapter.isVolume() */
        JSON.stringify([literal, quoted, templated, block, chapter.isCached()]);
        ''',
        context: {
          'chapter': {'isCached': false},
        },
      );

      expect(result, [
        'chapter.isVip()',
        'chapter.isPay()',
        'chapter.isVip()',
        'chapter.isVolume()',
        false,
      ]);
    });

    test('normalizer handles whitespace and global-scope execution', () async {
      final result = await jsEngine.evaluateWithContext(
        'JSON.stringify([chapter.isVip   (   ), chapter.isPay\n(\n)])',
        context: {
          'chapter': {'isVip': false, 'isPay': true},
        },
        globalScope: true,
      );

      expect(result, [false, true]);
    });

    test('normalizer does not rewrite non-chapter member calls', () async {
      final result = await jsEngine.evaluateWithContext(
        '''
        var book = { isVip: false };
        var source = { isPay: true };
        var bookFailed = false;
        var sourceFailed = false;
        try { book.isVip(); } catch (e) { bookFailed = true; }
        try { source.isPay(); } catch (e) { sourceFailed = true; }
        JSON.stringify([bookFailed, sourceFailed, chapter.isCached()]);
        ''',
        context: {
          'chapter': {'isCached': true},
        },
      );

      expect(result, [true, true, true]);
    });

    test('normalizer ignores regex literals', () async {
      final result = await jsEngine.evaluateWithContext(
        r'''
        var pattern = /chapter.isVip()/;
        JSON.stringify([String(pattern), pattern.test('chapter.isVip'), chapter.isCached()]);
        ''',
        context: {
          'chapter': {'isCached': true},
        },
      );

      expect(result, ['/chapter.isVip()/', true, true]);
    });

    test(
      'template interpolation remains outside legacy normalization boundary',
      () async {
        final result = await jsEngine.evaluateWithContext(
          r'''
        var literal = `chapter.isVip()`;
        literal;
        ''',
          context: {
            'chapter': {'isVip': false},
          },
        );

        expect(result, 'chapter.isVip()');
        expect(
          () => jsEngine.evaluateWithContext(
            r'`${chapter.isVip()}`',
            context: {
              'chapter': {'isVip': false},
            },
          ),
          throwsA(isA<JavaScriptEvaluationException>()),
        );
      },
    );
  });
}
