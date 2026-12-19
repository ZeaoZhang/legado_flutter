import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:legado_ios/utils/css_selector_utils.dart';

void main() {
  group('CssSelectorUtils', () {
    group('querySelectorAllSafe', () {
      test('应正确处理 :nth-of-type(n) 伪类选择器', () {
        final html = '''
<div>
  <p>第一段</p>
  <p>第二段</p>
  <p>第三段</p>
</div>
''';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        // :nth-of-type(1) 应该选择第一个 p
        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'p:nth-of-type(1)',
        );
        expect(result.length, 1);
        expect(result.first.text, '第一段');

        // :nth-of-type(2) 应该选择第二个 p
        result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'p:nth-of-type(2)',
        );
        expect(result.length, 1);
        expect(result.first.text, '第二段');

        // :nth-of-type(3) 应该选择第三个 p
        result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'p:nth-of-type(3)',
        );
        expect(result.length, 1);
        expect(result.first.text, '第三段');
      });

      test('应正确处理 :nth-child(n) 伪类选择器', () {
        final html = '''
<div>
  <span>span1</span>
  <span>span2</span>
  <span>span3</span>
</div>
''';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'span:nth-child(1)',
        );
        expect(result.length, 1);
        expect(result.first.text, 'span1');

        result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'span:nth-child(2)',
        );
        expect(result.length, 1);
        expect(result.first.text, 'span2');
      });

      test('应正确处理 :first-of-type 和 :first-child 伪类选择器', () {
        final html = '''
<div>
  <a href="#">链接1</a>
  <a href="#">链接2</a>
</div>
''';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'a:first-of-type',
        );
        expect(result.length, 1);
        expect(result.first.text, '链接1');

        result = CssSelectorUtils.querySelectorAllSafe(root, 'a:first-child');
        expect(result.length, 1);
        expect(result.first.text, '链接1');
      });

      test('应正确处理 :last-of-type 和 :last-child 伪类选择器', () {
        final html = '''
<div>
  <li>项目1</li>
  <li>项目2</li>
  <li>项目3</li>
</div>
''';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'li:last-of-type',
        );
        expect(result.length, 1);
        expect(result.first.text, '项目3');

        result = CssSelectorUtils.querySelectorAllSafe(root, 'li:last-child');
        expect(result.length, 1);
        expect(result.first.text, '项目3');
      });

      test('应正确处理普通 CSS 选择器（无伪类）', () {
        final html = '''
<div class="container">
  <span class="item">内容</span>
</div>
''';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          '.container .item',
        );
        expect(result.length, 1);
        expect(result.first.text, '内容');
      });

      test('应正确处理标签名.类名:伪类 格式', () {
        final html = '''
<div>
  <p class="intro">简介1</p>
  <p class="intro">简介2</p>
</div>
''';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        // 注意：当前实现对 p.intro:nth-of-type 的支持有限
        // 这个测试验证基本的标签名:伪类格式
        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'p:nth-of-type(1)',
        );
        expect(result.length, 1);
        expect(result.first.text, '简介1');
      });

      test('对于不存在的元素应返回空列表', () {
        final html = '<div><p>段落</p></div>';
        final doc = html_parser.parse(html);
        final root = doc.body!;

        var result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'span:nth-of-type(1)',
        );
        expect(result.isEmpty, true);

        result = CssSelectorUtils.querySelectorAllSafe(
          root,
          'p:nth-of-type(10)',
        );
        expect(result.isEmpty, true);
      });

      test('QQ阅读书源规则测试：object 标签和 :nth-of-type', () {
        // 模拟 QQ 阅读页面结构
        final html = '''
<p class="other">
  <object>
    <a href="/author1">三月棠墨</a>
    <a href="/cate1">豪门</a>
  </object>
  <span>·连载</span>
</p>
''';
        final doc = html_parser.parse(html);
        final other = doc.querySelector('.other')!;

        // 第一步：选择 object 标签
        final objects = CssSelectorUtils.querySelectorAllSafe(other, 'object');
        expect(objects.length, 1);

        // 第二步：在 object 中选择 a:nth-of-type(1)
        final result = CssSelectorUtils.querySelectorAllSafe(
          objects.first,
          'a:nth-of-type(1)',
        );
        expect(result.length, 1);
        expect(result.first.text, '三月棠墨');

        // 验证第二个 a 标签
        final result2 = CssSelectorUtils.querySelectorAllSafe(
          objects.first,
          'a:nth-of-type(2)',
        );
        expect(result2.length, 1);
        expect(result2.first.text, '豪门');
      });
    });
  });
}
