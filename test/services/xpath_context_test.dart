import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';

void main() {
  group('EnhancedXPathParser 单元素上下文测试', () {
    // 模拟单个 tr 元素的 HTML（从完整页面中提取的一行）
    const trHtml = '''
<tr class="even">
  <td class="index">1</td>
  <td class="name">
    <a class="title" href="/book/159689">灵魂交易所</a>
  </td>
  <td class="author">
    <a class="author" href="/people/23309959">最爱吃锅包肉</a>
  </td>
</tr>
''';

    test('在 tr 元素上下文中执行 //a[@class="author"]/text() 应返回作者名', () {
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="author"]/text()',
        trHtml,
      );

      expect(result, isA<List>());
      final authors = result as List;
      expect(authors.length, equals(1));
      expect(authors[0], equals('最爱吃锅包肉'));
    });

    test('在 tr 元素上下文中执行 //*[@class="title"]/text() 应返回书名', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@class="title"]/text()',
        trHtml,
      );

      expect(result, isA<List>());
      final names = result as List;
      expect(names.length, equals(1));
      expect(names[0], equals('灵魂交易所'));
    });

    test('在 tr 元素上下文中执行 //*[@class="title"]/@href 应返回书籍URL', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@class="title"]/@href',
        trHtml,
      );

      expect(result, isA<List>());
      final urls = result as List;
      expect(urls.length, equals(1));
      expect(urls[0], equals('/book/159689'));
    });

    test('在 tr 元素上下文中执行 //a[@class="title"]/text() 也应返回书名', () {
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="title"]/text()',
        trHtml,
      );

      expect(result, isA<List>());
      final names = result as List;
      expect(names.length, equals(1));
      expect(names[0], equals('灵魂交易所'));
    });
  });
}
