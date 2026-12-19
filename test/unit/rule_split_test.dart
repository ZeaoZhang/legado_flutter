@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('规则分割测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('复合规则应该作为一个整体返回', () async {
      // 真实的 kanman 书源规则
      const rule = r'''$.data.current_chapter.chapter_img_list@js:
header={"Referer":baseUrl};
headers={"headers":JSON.stringify(header)};
result.split("\n").map(x=>'<img src="'+x+','+JSON.stringify(headers)+'">').join("\n")''';

      // 模拟完整的 JSON 响应
      const mockJson = '''
{
  "data": {
    "current_chapter": {
      "chapter_img_list": [
        "https://hw-chapter2.kaimanhua.com/comic/F/img1.jpg",
        "https://hw-chapter2.kaimanhua.com/comic/F/img2.jpg",
        "https://hw-chapter2.kaimanhua.com/comic/F/img3.jpg",
        "https://hw-chapter2.kaimanhua.com/comic/F/img4.jpg",
        "https://hw-chapter2.kaimanhua.com/comic/F/img5.jpg"
      ]
    }
  }
}
''';

      final result = await analyzer.analyze(
        rule,
        mockJson,
        baseUrl: 'https://m.kanman.com',
      );

      // 验证
      expect(result, isNotNull, reason: '结果不应为空');
      final resultStr = result.toString();

      // 检查是否包含多个 <img> 标签
      final imgCount = RegExp(r'<img').allMatches(resultStr).length;
      expect(imgCount, equals(5), reason: '应该有 5 个 <img> 标签');

      // 确保结果不是数组格式
      expect(resultStr.startsWith('<img'), true, reason: '结果应该以 <img 开头，而不是数组');
      expect(resultStr.contains('["'), false, reason: '结果不应该包含数组格式 ["');
    });
  });
}
