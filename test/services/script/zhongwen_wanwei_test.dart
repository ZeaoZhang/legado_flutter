@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/services/javascript/js_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('中文万维书源规则测试', () {
    late JsEngine engine;

    setUp(() async {
      engine = JsEngine.create();
      await engine.initialize();
    });

    tearDown(() {
      engine.dispose();
    });

    test('ruleToc.chapterList - 应正确解析章节列表并生成URL', () async {
      // 模拟 API 返回的数据
      const mockApiResponse = '''
{
  "list": [
    {
      "name": "第一卷",
      "bookChapters": [
        {"name": "第1章 开始", "bookid": "12345", "id": "001", "wordCount": 3000, "updateDate": "2024-01-01"},
        {"name": "第2章 发展", "bookid": "12345", "id": "002", "wordCount": 3500, "updateDate": "2024-01-02"}
      ]
    },
    {
      "name": "第二卷",
      "bookChapters": [
        {"name": "第3章 高潮", "bookid": "12345", "id": "003", "wordCount": 4000, "updateDate": "2024-01-03"}
      ]
    }
  ]
}
''';

      // 模拟书源规则（简化版）
      // 注意：返回数组需要 JSON.stringify 才能得到字符串
      const script = '''
let v = [], list = [];
JSON.parse(result).list.map(\$ => {
  V = \$.name;
  if(v[v.length-1] != V && !/^\\s*\$/.test(V)) {
    v.push(V);
    list.push({name: '📖[' + V + ']📖', volume: true});
  }
  \$.bookChapters.map(\$ => {
    return list.push({
      name: \$.name,
      url: \`https://readbook-service-freebook.cread.com/cx/itf/chapterRead?bookId=\${\$.bookid}&chapterId=\${\$.id}\`,
      info: \`章节字数：\${\$.wordCount}　更新时间：\${\$.updateDate}\`
    });
  });
});
JSON.stringify(v.length < 2 ? list.filter(\$ => !\$.volume) : list)
''';

      final result = await engine.evaluateWithContext(
        script,
        context: {'result': mockApiResponse},
      );

      expect(result, isNotNull);
      // JsEngine 返回解析后的对象，需要转换为字符串进行验证
      final resultStr = result.toString();

      // 验证URL正确生成（关键测试点！）
      expect(resultStr, contains('bookId=12345&chapterId=001'));
      expect(resultStr, contains('bookId=12345&chapterId=002'));
      expect(resultStr, contains('bookId=12345&chapterId=003'));

      // 验证章节信息正确生成
      expect(resultStr, contains('章节字数：3000'));
      expect(resultStr, contains('更新时间：2024-01-01'));

      // 验证卷标题正确生成
      expect(resultStr, contains('📖[第一卷]📖'));
      expect(resultStr, contains('📖[第二卷]📖'));

      // 输出结果供人工检查
      print('解析结果：');
      print(resultStr);
    });

    test('简化的URL生成测试 - 确保模板字符串替换正常', () async {
      // 注意：返回数组需要 JSON.stringify 才能得到字符串
      const script = '''
let chapters = [
  {bookid: "B001", id: "C001", name: "第一章"},
  {bookid: "B001", id: "C002", name: "第二章"}
];
let list = chapters.map(\$ => ({
  name: \$.name,
  url: \`https://api.example.com/read?bookId=\${\$.bookid}&chapterId=\${\$.id}\`
}));
JSON.stringify(list)
''';

      final result = await engine.evaluateWithContext(script, context: {});

      expect(result, isNotNull);
      // JsEngine 返回解析后的对象，需要转换为字符串进行验证
      final resultStr = result.toString();
      expect(resultStr, isNot(contains('bookId=\$'))); // 不应该包含未替换的 $
      expect(resultStr, contains('bookId=B001'));
      expect(resultStr, contains('chapterId=C001'));
      expect(resultStr, contains('chapterId=C002'));
    });
  });
}
