@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

/// 测试新增功能：JSContext src 变量支持
/// 注意：cache 全局变量已在 JsEngine 合并时移除，相关测试已删除
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('新增功能测试', () {
    test('JSContext src 变量支持', () {
      // 测试 src 变量可以传入
      final context = JSContext(
        baseUrl: 'https://example.com',
        result: 'test result',
        src: 'https://example.com/image.jpg',
      );

      expect(context.variables['src'], equals('https://example.com/image.jpg'));
      expect(context.variables['baseUrl'], equals('https://example.com'));
      expect(context.variables['result'], equals('test result'));
    });

    test('JSContext src 变量为空时不设置', () {
      // 测试 src 为 null 或空字符串时不设置变量
      final context1 = JSContext(
        baseUrl: 'https://example.com',
        result: 'test result',
      );

      expect(context1.variables.containsKey('src'), isFalse);

      final context2 = JSContext(
        baseUrl: 'https://example.com',
        result: 'test result',
        src: '',
      );

      expect(context2.variables.containsKey('src'), isFalse);
    });

    test('JSContext copyWith 支持 src', () {
      final original = JSContext(
        baseUrl: 'https://example.com',
        result: 'original',
      );

      final copied = original.copyWith(src: 'https://example.com/new.jpg');

      expect(copied.variables['src'], equals('https://example.com/new.jpg'));
    });
  });
}
