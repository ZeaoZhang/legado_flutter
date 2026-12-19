@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

/// 测试 eval() polyfill 是否正确处理变量声明注入
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JavaScript eval() polyfill 测试', () {
    late JsEngine jsEngine;

    setUp(() async {
      jsEngine = JsEngine.create();
      await jsEngine.initialize();
    });

    tearDown(() {
      jsEngine.dispose();
    });

    test('eval() 应该将简单变量声明注入到全局作用域', () async {
      // 模拟书源中的 eval 模式：
      // s = r.match(/var\s\w+\s*=\s*"\w+";/g).join('');
      // eval(s);
      // 然后使用这些变量
      final script = '''
        // 模拟从页面提取的变量定义
        var s = 'var vw="abc123"; var abw="def456";';
        eval(s);

        // 返回变量值，验证它们被正确注入
        vw + "," + abw;
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(result, equals('abc123,def456'));
    });

    test('eval() 应该处理多个变量声明', () async {
      final script = '''
        var varDefs = 'var a="1"; var b="2"; var c="3"; var d="4";';
        eval(varDefs);
        a + b + c + d;
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      // 结果可能是字符串 '1234' 或数字 1234，取决于 eval 实现
      // 重要的是变量被正确注入到作用域
      expect(result.toString(), equals('1234'));
    });

    test('eval() 应该处理单引号字符串', () async {
      final script = '''
        var s = "var x='hello'; var y='world';";
        eval(s);
        x + " " + y;
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(result, equals('hello world'));
    });

    test('eval() 对于非变量声明代码应该正常执行', () async {
      final script = '''
        var result = eval("1 + 2 + 3");
        result;
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      // JS 引擎返回字符串，需要比较字符串形式
      expect(result.toString(), equals('6'));
    });

    test('eval() 返回表达式结果', () async {
      final script = '''
        eval("'test' + 'value'");
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(result, equals('testvalue'));
    });

    test('复杂场景：模拟 zym888 书源的 eval 模式', () async {
      // 这个测试模拟真实书源中的使用场景
      final script = '''
        // 模拟从网页提取的反爬虫变量
        var pageContent = 'var vw="token1"; var abw="token2"; var sign="signature123";';

        // 提取变量定义（模拟 match 操作）
        // 在真实场景中：s = r.match(/var\\s\\w+\\s*=\\s*"\\w+";/g).join('');
        var s = pageContent;

        // 执行 eval 注入变量
        eval(s);

        // 使用这些变量构建请求参数（模拟真实使用场景）
        var params = "vw=" + vw + "&abw=" + abw + "&sign=" + sign;
        params;
      ''';

      final result = await jsEngine.evaluateWithContext(script);
      expect(result, equals('vw=token1&abw=token2&sign=signature123'));
    });
  });
}
