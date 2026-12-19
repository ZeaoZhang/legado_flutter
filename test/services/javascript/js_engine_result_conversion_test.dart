@Tags(['js'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/js_runtime_native.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Apple runtime identifies Promise completions',
    () {
      final runtime = createLegadoJavascriptRuntime(minimal: true);
      addTearDown(runtime.dispose);
      expect(runtime.evaluate('Promise.resolve(42)').isPromise, isTrue);
      expect(runtime.evaluate('({then: 1, catch: 2})').isPromise, isFalse);
    },
    skip: !Platform.isMacOS && !Platform.isIOS,
  );

  group('JsEngine 结果转换测试', () {
    late JsEngine engine;

    setUp(() async {
      engine = JsEngine.create();
      await engine.initialize();
    });

    tearDown(() {
      engine.dispose();
    });

    test('应将对象字面量转换为 Map（不需要 JSON.stringify）', () async {
      final result = await engine.evaluateWithContext(
        "({turl:'https://example.com/toc', n:1})",
        context: const {},
      );
      expect(result, isA<Map>());
      expect((result as Map)['turl'], equals('https://example.com/toc'));
      expect(result['n'], equals(1));
    });

    test('应将数组字面量转换为 List（不需要 JSON.stringify）', () async {
      final result = await engine.evaluateWithContext(
        '([1,2,3])',
        context: const {},
      );
      expect(result, isA<List>());
      expect((result as List).length, equals(3));
    });

    test('应将带 toJSON 的自定义对象数组转换为 List<Map>', () async {
      final result = await engine.evaluateWithContext('''
function Item(v) { this.v = v; }
Item.prototype.toJSON = function() { return {v: this.v}; };
([new Item(1), new Item(2)])
''', context: const {});

      expect(result, isA<List>());
      final list = result as List;
      expect(list, hasLength(2));
      expect(list.first, isA<Map>());
      expect((list.first as Map)['v'], equals(1));
      expect((list[1] as Map)['v'], equals(2));
    });
  });
}
