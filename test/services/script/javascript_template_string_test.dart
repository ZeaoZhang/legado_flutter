@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/services/javascript/js_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JavaScript ES6 Template String Tests', () {
    late JsEngine engine;

    setUp(() async {
      engine = JsEngine.create();
      await engine.initialize();
    });

    tearDown(() {
      engine.dispose();
    });

    test(
      'should correctly evaluate ES6 template literals with variable substitution',
      () async {
        // 模拟书源规则中的场景：使用 ES6 模板字符串构建 URL
        const script = '''
let bookid = "12345";
let id = "67890";
let url = \`https://example.com/read?bookId=\${bookid}&chapterId=\${id}\`;
url
''';

        final result = await engine.evaluateWithContext(script, context: {});

        expect(result, isNotNull);
        expect(
          result,
          equals('https://example.com/read?bookId=12345&chapterId=67890'),
        );
      },
    );

    test('should handle template literals inside map function', () async {
      // 模拟实际书源规则：在 map 函数中使用模板字符串
      // 注意：返回对象/数组需要 JSON.stringify 才能得到字符串
      const script = '''
let result = '[{"bookid": "111", "id": "222"}, {"bookid": "333", "id": "444"}]';
let list = [];
JSON.parse(result).map(\$ => {
  list.push({
    url: \`https://api.example.com/chapter?bookId=\${\$.bookid}&chapterId=\${\$.id}\`
  });
});
JSON.stringify(list)
''';

      final result = await engine.evaluateWithContext(script, context: {});

      expect(result, isNotNull);
      // 结果可能是字符串或解析后的对象，转换为字符串进行验证
      final resultStr = result.toString();
      expect(resultStr, contains('bookId=111'));
      expect(resultStr, contains('chapterId=222'));
      expect(resultStr, contains('bookId=333'));
      expect(resultStr, contains('chapterId=444'));
    });

    test(
      'should handle nested template literals in object properties',
      () async {
        // 注意：返回对象需要 JSON.stringify 才能得到字符串
        const script = '''
let data = { bookid: "abc", id: "xyz", wordCount: 1000 };
let chapter = {
  name: "Chapter 1",
  url: \`https://reader.example.com/read?b=\${data.bookid}&c=\${data.id}\`,
  info: \`字数：\${data.wordCount}字\`
};
JSON.stringify(chapter)
''';

        final result = await engine.evaluateWithContext(script, context: {});

        expect(result, isNotNull);
        // 结果可能是字符串或解析后的对象，转换为字符串进行验证
        final resultStr = result.toString();
        expect(resultStr, contains('b=abc'));
        expect(resultStr, contains('c=xyz'));
        expect(resultStr, contains('字数：1000字'));
      },
    );

    test('should handle complex template literal with expressions', () async {
      const script = '''
let items = [1, 2, 3];
let str = \`Count: \${items.length}, First: \${items[0]}, Sum: \${items.reduce((a,b) => a+b, 0)}\`;
str
''';

      final result = await engine.evaluateWithContext(script, context: {});

      expect(result, equals('Count: 3, First: 1, Sum: 6'));
    });

    test(
      'should handle template literal with arrow function returning template',
      () async {
        // 测试复杂场景：箭头函数内返回模板字符串
        const script = '''
let buildUrl = (book, chapter) => \`https://api.com/read?b=\${book}&c=\${chapter}\`;
let result = buildUrl("mybook", "chapter1");
result
''';

        final result = await engine.evaluateWithContext(script, context: {});

        expect(result, equals('https://api.com/read?b=mybook&c=chapter1'));
      },
    );
  });
}
