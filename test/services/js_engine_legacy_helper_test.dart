@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:test/test.dart' show Tags;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await JsEngine.resetInstance();
  });

  test(
    'legacy runtime should expose java bridge inside isolated scripts',
    () async {
      final engine = JsEngine.instance;

      final result = await engine.evaluateWithContext(
        'typeof java === "object" && typeof java.get === "function"',
        isolate: true,
      );

      expect(result, isTrue);
    },
  );

  test(
    'legacy runtime cache helper should support put/get/delete and memory store',
    () async {
      final engine = JsEngine.instance;

      final result = await engine.evaluateWithContext('''
cache.put("k", "v", 60);
cache.putMemory("mk", 7);
var snapshot = [
  cache.get("k"),
  cache.getFromMemory("mk"),
  cache.delete("k"),
  cache.get("k") === undefined,
  cache.removeFromMemory("mk"),
  cache.getFromMemory("mk") === undefined
];
JSON.stringify(snapshot);
''', isolate: true);

      expect(result, equals(['v', 7, 'v', true, 7, true]));
    },
  );

  test('getimg should derive 27jj cover url from book link', () async {
    final engine = JsEngine.instance;

    final result = await engine.evaluateWithContext(
      'getimg(result)',
      context: <String, dynamic>{
        'result': '/book/122541/',
        'baseUrl': 'https://www.27jj.org/search/',
      },
      isolate: true,
    );

    expect(
      result,
      equals('https://www.27jj.org/images/122/122541/122541s.jpg'),
    );
  });
}
