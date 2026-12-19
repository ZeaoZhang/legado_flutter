@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JsEngine - isolate 执行包装', () {
    late JsEngine jsEngine;

    setUp(() async {
      jsEngine = JsEngine.create();
      await jsEngine.initialize();
    });

    tearDown(() {
      jsEngine.dispose();
    });

    test('isolate: true 支持箭头函数并返回最后表达式结果', () async {
      final script = '''
var arr = [1, 2, 3];
arr.map(x => x + 1).join(',');
''';

      final result = await jsEngine.evaluateWithContext(script, isolate: true);
      expect(result.toString(), equals('2,3,4'));
    });

    test('isolate: true 多次执行包含顶层 let 不应重复声明报错', () async {
      final script = '''
let keys = 1;
keys;
''';

      final r1 = await jsEngine.evaluateWithContext(script, isolate: true);
      final r2 = await jsEngine.evaluateWithContext(script, isolate: true);
      expect(r1.toString(), equals('1'));
      expect(r2.toString(), equals('1'));
    });
  });
}
