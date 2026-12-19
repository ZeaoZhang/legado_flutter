@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试CSS选择器索引范围支持
void main() {
  group('CSS索引范围测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('a.3:4@text 应该取第3个元素的文本', () async {
      final htmlContent = '''
        <div>
          <a>Link 0</a>
          <a>Link 1</a>
          <a>Link 2</a>
          <a>Link 3</a>
          <a>Link 4</a>
          <a>Link 5</a>
        </div>
      ''';

      final result = await analyzer.analyze('a.3:4@text', htmlContent);

      // 索引范围 3:4 应该取索引3的元素（第4个元素）
      expect(result, 'Link 3');
    });

    test('span.2:3@text 应该取第2个元素的文本', () async {
      final htmlContent = '''
        <div class="book_detail_content__SQOg8">
          <span>作者名</span>
          <span>状态</span>
          <span>分类1</span>
          <span>分类2</span>
          <span>字数</span>
        </div>
      ''';

      final result = await analyzer.analyze(
        '.book_detail_content__SQOg8 span.2:3@text',
        htmlContent,
      );

      // 索引范围 2:3 应该取索引2的元素
      expect(result, '分类1');
    });

    test('a.0@text 应该仍然正常工作（单个索引）', () async {
      final htmlContent = '''
        <div>
          <a>First Link</a>
          <a>Second Link</a>
        </div>
      ''';

      final result = await analyzer.analyze('a.0@text', htmlContent);

      expect(result, 'First Link');
    });
  });
}
