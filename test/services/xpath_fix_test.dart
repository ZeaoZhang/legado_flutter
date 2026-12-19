import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';
import 'package:html/dom.dart' as dom;

void main() {
  group('EnhancedXPathParser 黑岩网站书源测试', () {
    // 模拟黑岩网站的HTML结构
    const html = '''
<!DOCTYPE html>
<html>
<body>
<table>
  <tbody id="resultDiv">
    <tr class="even">
      <td class="index">1</td>
      <td class="name">
        <a class="title" href="/book/159689">灵魂交易所</a>
      </td>
      <td class="author">
        <a class="author" href="/people/23309959">最爱吃锅包肉</a>
      </td>
    </tr>
    <tr>
      <td class="index">2</td>
      <td class="name">
        <a class="title" href="/book/157047">女儿喜欢后爸</a>
      </td>
      <td class="author">
        <a class="author" href="/people/23685672">毛绒绒的小发卡</a>
      </td>
    </tr>
  </tbody>
</table>
</body>
</html>
''';

    test('XPath //*[@id="resultDiv"]/tr 应该找到2个tr元素', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@id="resultDiv"]/tr',
        html,
      );

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements.length, equals(2));

      // 验证是 tr 元素
      for (final element in elements) {
        expect(element, isA<dom.Element>());
        expect((element as dom.Element).localName, equals('tr'));
      }
    });

    test('XPath //a[@class="title"]/text() 应该返回书名列表', () {
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="title"]/text()',
        html,
      );

      expect(result, isA<List>());
      final titles = result as List;
      expect(titles.length, equals(2));
      expect(titles[0], equals('灵魂交易所'));
      expect(titles[1], equals('女儿喜欢后爸'));
    });

    test('XPath //a[@class="author"]/text() 应该返回作者列表', () {
      final result = EnhancedXPathParser.executeXPath(
        '//a[@class="author"]/text()',
        html,
      );

      expect(result, isA<List>());
      final authors = result as List;
      expect(authors.length, equals(2));
      expect(authors[0], equals('最爱吃锅包肉'));
      expect(authors[1], equals('毛绒绒的小发卡'));
    });

    test('XPath //*[@class="title"]/@href 应该返回链接列表', () {
      final result = EnhancedXPathParser.executeXPath(
        '//*[@class="title"]/@href',
        html,
      );

      expect(result, isA<List>());
      final hrefs = result as List;
      expect(hrefs.length, equals(2));
      expect(hrefs[0], equals('/book/159689'));
      expect(hrefs[1], equals('/book/157047'));
    });

    test('XPath 使用单引号 //*[@id=\'resultDiv\']/tr 也应该工作', () {
      final result = EnhancedXPathParser.executeXPath(
        "//*[@id='resultDiv']/tr",
        html,
      );

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements.length, equals(2));
    });
  });

  group('EnhancedXPathParser 边界情况测试', () {
    test('空条件的segment应该匹配所有标签', () {
      const html = '<div><p>A</p><p>B</p></div>';
      final result = EnhancedXPathParser.executeXPath('//p', html);

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements.length, equals(2));
    });

    test('带位置索引的XPath [1] 应该只返回第一个元素', () {
      const html = '<div><p>A</p><p>B</p><p>C</p></div>';
      final result = EnhancedXPathParser.executeXPath('//p[1]', html);

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements.length, equals(1));
      expect((elements[0] as dom.Element).text, equals('A'));
    });

    test('属性存在检查 [@href] 应该工作', () {
      const html = '<div><a href="/test">Link</a><span>Text</span></div>';
      final result = EnhancedXPathParser.executeXPath('//a[@href]', html);

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements.length, equals(1));
    });

    test('带位置索引的后代 XPath 应按同父节点分组计算位置', () {
      const html = '''
<div class="root">
  <div class="section">
    <div class="card mt20"><p>非目录1</p></div>
  </div>
  <div class="section">
    <div class="card mt20"><p>非目录2</p></div>
    <div class="card mt20">
      <ul class="dirlist clearfix">
        <li>目标章节</li>
      </ul>
    </div>
  </div>
</div>
''';

      // 该规则来自真实书源场景：
      // //div[@class="card mt20"][2] 里的 [2] 应在同父节点范围内判断，
      // 否则会错误选中“全局第二个 card mt20”并导致目录为空。
      final result = EnhancedXPathParser.executeXPath(
        '//div[@class="card mt20"][2]//ul[@class="dirlist clearfix"]/li',
        html,
      );

      expect(result, isA<List>());
      final elements = result as List;
      expect(elements.length, equals(1));
      expect((elements.first as dom.Element).text.trim(), equals('目标章节'));
    });
  });
}
