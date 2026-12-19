@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer AND 文本拼接兼容测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('选择器文本 AND 规则应拼接为字符串，供后续 JS replace 使用', () async {
      const html = '''
<div class="row">
  <div class="item-value">Chapter 123</div>
  <div class="item-time">2 hours ago</div>
</div>
''';

      final result = await analyzer.analyze(
        '.item-value@text&&.item-time@text\n<js>result.replace(/\\n/, " • ")</js>',
        html,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(result, equals('Chapter 123 • 2 hours ago'));
    });

    test('没有外层容器的并列 HTML 片段也应支持 AND 文本拼接', () async {
      const html = '''
<div class="item-value">Chapter 123</div><div class="item-time">2 hours ago</div>
''';

      final result = await analyzer.analyze(
        '.item-value@text&&.item-time@text\n<js>result.replace(/\\n/, " • ")</js>',
        html,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(result, equals('Chapter 123 • 2 hours ago'));
    });

    test('缺少冒号的 https// 绝对链接应被归一化', () async {
      const html = '''
<div class="row">
  <h3><a href="https//readnovelfull.com/demo-book.html">Demo</a></h3>
</div>
''';

      final result = await analyzer.analyze(
        'h3 a@href',
        html,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(result, equals('https://readnovelfull.com/demo-book.html'));
    });

    test('readnovelfull href<js> 拼接应得到合法绝对链接', () async {
      const html = '''
<div class="row">
  <h3 class="novel-title">
    <a href="/immortality-begin-with-alchemy-grandmaster.html">Immortality begin with Alchemy Grandmaster</a>
  </h3>
</div>
''';

      final result = await analyzer.analyze(
        "h3 a@href<js>'https://readnovelfull.com'+result</js>",
        html,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(
        result,
        equals(
          'https://readnovelfull.com/immortality-begin-with-alchemy-grandmaster.html',
        ),
      );
    });

    test('CSS+<js> 返回 HTML 后，后续 AND 文本规则与 JS 后缀应继续拿到字符串', () async {
      const html = '''
<div class="row">
  <h3 class="novel-title">
    <a href="/demo-book.html">Demo Book</a>
  </h3>
</div>
''';

      const rule = r'''
h3 a@href<js>'<div class="item-value">Chapter 123</div><div class="item-time">2 hours ago</div>'</js>.item-value@text&&.item-time@text
<js>result.replace(/\n/, " • ")</js>
''';

      final result = await analyzer.analyze(
        rule,
        html,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(result, equals('Chapter 123 • 2 hours ago'));
    });

    test('CSS+<js> 中间 HTML 再单独喂给 suffix 规则时应得到完整字符串', () async {
      const html = '''
<div class="row">
  <h3 class="novel-title">
    <a href="/demo-book.html">Demo Book</a>
  </h3>
</div>
''';

      final intermediate = await analyzer.analyze(
        r'''h3 a@href<js>'<div class="item-value">Chapter 123</div><div class="item-time">2 hours ago</div>'</js>''',
        html,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(
        intermediate,
        equals(
          '<div class="item-value">Chapter 123</div><div class="item-time">2 hours ago</div>',
        ),
      );

      final result = await analyzer.analyze(
        '.item-value@text&&.item-time@text\n<js>result.replace(/\\n/, " • ")</js>',
        intermediate,
        baseUrl: 'https://readnovelfull.com',
      );

      expect(result, equals('Chapter 123 • 2 hours ago'));
    });
  });
}
