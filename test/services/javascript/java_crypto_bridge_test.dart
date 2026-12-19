@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String _stripQuotes(String value) {
    final trimmed = value.trim();
    if (trimmed.length >= 2 &&
        ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
            (trimmed.startsWith("'") && trimmed.endsWith("'")))) {
      return trimmed.substring(1, trimmed.length - 1);
    }
    return trimmed;
  }

  group('JsBridge 同步返回值与加解密', () {
    late JsEngine jsEngine;

    setUp(() async {
      jsEngine = JsEngine.create();
      await jsEngine.initialize();
    });

    tearDown(() {
      jsEngine.dispose();
    });

    test('java.now/java.randomUUID 可同步返回', () async {
      final now = await jsEngine.evaluateWithContext('java.now()');
      expect(now, isA<int>());

      final uuid = await jsEngine.evaluateWithContext('java.randomUUID()');
      final uuidStr = _stripQuotes(uuid.toString()).toLowerCase();
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(uuidStr),
        isTrue,
      );
    });

    test('java.createSymmetricCrypto 返回对象并支持 decryptStr', () async {
      final script = r'''
var data = "hello";
var type = "AES/CBC/PKCS5Padding";
var key = "f041c49714d39908";
var iv = "0123456789abcdef";
var c = java.createSymmetricCrypto(type, key, iv);
var enc = c.encryptBase64(data);
c.decryptStr(enc);
''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(_stripQuotes(result.toString()), equals('hello'));
    });
  });
}
