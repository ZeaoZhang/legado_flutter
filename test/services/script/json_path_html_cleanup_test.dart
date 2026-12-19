import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';

/// 测试JSONPath解析器对HTML包裹JSON的处理
void main() {
  group('EnhancedJsonPathParser HTML清理', () {
    test('处理<pre>标签包裹的JSON对象', () {
      const htmlContent =
          '<pre style="word-wrap: break-word; white-space: pre-wrap;">{"data":null,"status":1,"msg":"success"}</pre>';
      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$.status',
        htmlContent,
      );
      expect(result, 1);
    });

    test('处理<pre>标签包裹的JSON数组', () {
      const htmlContent = '<pre>[{"name":"test1"},{"name":"test2"}]</pre>';
      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$[0].name',
        htmlContent,
      );
      expect(result, 'test1');
    });

    test('处理body标签中的<pre>标签', () {
      const htmlContent = '''
<!DOCTYPE html>
<html>
<body>
<pre style="word-wrap: break-word;">{"data":{"items":[1,2,3]},"status":"ok"}</pre>
</body>
</html>''';
      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$.status',
        htmlContent,
      );
      expect(result, 'ok');
    });

    test('直接处理纯JSON对象', () {
      const jsonContent = '{"name":"test","value":123}';
      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$.value',
        jsonContent,
      );
      expect(result, 123);
    });

    test('直接处理纯JSON数组', () {
      const jsonContent = '[{"id":1},{"id":2},{"id":3}]';
      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$[1].id',
        jsonContent,
      );
      expect(result, 2);
    });

    test('处理带有复杂HTML结构的JSON', () {
      const htmlContent = '''
<html>
<head><title>API Response</title></head>
<body>
{"code":200,"data":{"list":["a","b","c"]}}
</body>
</html>''';
      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$.code',
        htmlContent,
      );
      expect(result, 200);
    });

    test('处理真实场景的<pre>标签响应', () {
      // 模拟真实的浏览器渲染API响应
      const htmlContent =
          '<pre style="word-wrap: break-word; white-space: pre-wrap;">{"data":null,"status":0,"message":"参数错误"}</pre>';
      final statusResult = EnhancedJsonPathParser.executeJsonPath(
        r'$.status',
        htmlContent,
      );
      final messageResult = EnhancedJsonPathParser.executeJsonPath(
        r'$.message',
        htmlContent,
      );
      expect(statusResult, 0);
      expect(messageResult, '参数错误');
    });
  });
}
