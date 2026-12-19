@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试 Legado 索引语法解析
void main() {
  test('Parse Legado index syntax in selector', () {
    final analyzer = RuleAnalyzer();

    final testHtml = '''
      <div class="info">
        <a href="/book1">Book 1</a>
        <a href="/book2">Book 2</a>
        <a href="/book3">Book 3</a>
      </div>
    ''';

    // 测试 .info a.0@text - 应该返回 "Book 1"
    analyzer.analyze('.info a.0@text', testHtml).then((result) {
      expect(result, equals('Book 1'));
    });

    // 测试 .info a.1@text - 应该返回 "Book 2"
    analyzer.analyze('.info a.1@text', testHtml).then((result) {
      expect(result, equals('Book 2'));
    });

    // 测试 .info a.2@href - 应该返回 "/book3"
    analyzer.analyze('.info a.2@href', testHtml).then((result) {
      expect(result, equals('/book3'));
    });

    // 测试 .info a@text.0 - 旧的索引语法
    analyzer.analyze('.info a@text.0', testHtml).then((result) {
      expect(result, equals('Book 1'));
    });
  });
}
