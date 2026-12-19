@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('复合规则数组转换测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('JSONPath@js: 规则应该正确处理数组并转换为换行符分隔的字符串', () async {
      // 模拟 kanman.com API 返回的 JSON
      const mockJson = '''
{
  "data": {
    "current_chapter": {
      "chapter_img_list": [
        "https://image1.kanman.com/img1.jpg",
        "https://image2.kanman.com/img2.jpg",
        "https://image3.kanman.com/img3.jpg"
      ]
    }
  }
}
''';

      // 与 kanman.com 书源相同的规则
      const rule = r'''$.data.current_chapter.chapter_img_list@js:
header={"Referer":baseUrl};
headers={"headers":JSON.stringify(header)};
result.split("\n").map(x=>'<img src="'+x+','+JSON.stringify(headers)+'">').join("\n")''';

      final result = await analyzer.analyze(
        rule,
        mockJson,
        baseUrl: 'https://m.kanman.com',
      );

      // 验证
      expect(result, isNotNull, reason: '结果不应为空');
      final resultStr = result.toString();
      expect(resultStr.contains('<img'), true, reason: '结果应包含 <img> 标签');

      // 计算 <img> 标签数量
      final imgCount = RegExp(r'<img').allMatches(resultStr).length;
      expect(imgCount, equals(3), reason: '应该有 3 个 <img> 标签（对应3个图片URL）');

      // 验证每个图片URL都被正确处理
      expect(
        resultStr.contains('image1.kanman.com'),
        true,
        reason: '应包含第一个图片URL',
      );
      expect(
        resultStr.contains('image2.kanman.com'),
        true,
        reason: '应包含第二个图片URL',
      );
      expect(
        resultStr.contains('image3.kanman.com'),
        true,
        reason: '应包含第三个图片URL',
      );
    });

    test('简单 JSONPath 数组应该返回数组', () async {
      const mockJson = '''
{
  "images": ["url1", "url2", "url3"]
}
''';

      const rule = r'$.images';

      final result = await analyzer.analyze(rule, mockJson);

      // JSONPath 单独执行应该返回数组
      expect(result, isA<List>());
      expect((result as List).length, equals(3));
    });

    test('数组转换为换行符字符串后 split 应该正确工作', () async {
      // 直接测试数组转换逻辑
      final array = ['url1', 'url2', 'url3'];
      final joined = array.join('\n');

      // 模拟 JavaScript 的 split
      final splitResult = joined.split('\n');

      expect(splitResult.length, equals(3));
      expect(splitResult[0], equals('url1'));
      expect(splitResult[1], equals('url2'));
      expect(splitResult[2], equals('url3'));
    });
  });
}
