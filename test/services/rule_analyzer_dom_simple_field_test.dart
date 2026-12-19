@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  group('RuleAnalyzer DOM 简单字段提取测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('text 规则应返回元素文本', () async {
      final doc = html.parse(
        '<li><a href="index.php?moduleid=1025&zid=140327&type=4"><strong>One AUNT ADA</strong></a></li>',
      );
      final element = doc.querySelector('li')!;

      final result = await analyzer.analyze(
        'text',
        element,
        baseUrl: 'http://novel.tingroom.com/wap/',
      );

      expect(result, 'One AUNT ADA');
    });

    test('href 规则应返回解析后的绝对URL', () async {
      final doc = html.parse(
        '<a href="index.php?moduleid=1025&zid=140327&type=4">One AUNT ADA</a>',
      );
      final element = doc.querySelector('a')!;

      final result = await analyzer.analyze(
        'href',
        element,
        baseUrl: 'http://novel.tingroom.com/wap/',
      );

      expect(
        result,
        'http://novel.tingroom.com/wap/index.php?moduleid=1025&zid=140327&type=4',
      );
    });

    test(
      'leading @ can select a child or read a standalone attribute',
      () async {
        final doc = html.parse(
          '<div href="/current"><a href="/child">link</a></div>',
        );
        final element = doc.querySelector('div')!;
        expect(await analyzer.analyze('@a@href', element), '/child');
        expect(await analyzer.analyze('@href', element), '/current');
      },
    );

    test('ownText 规则应只提取直属文本', () async {
      final doc = html.parse('<a href="/x">A<span>B</span>C</a>');
      final element = doc.querySelector('a')!;

      final result = await analyzer.analyze(
        'ownText',
        element,
        baseUrl: 'http://example.com/',
      );

      expect(result, 'A C');
    });

    test('@html 规则应返回 outerHtml（兼容漫画 img 节点）', () async {
      const chapterHtml = '''
<div class="wrap">
  <img class="man_img" src="https://img.example.com/1.jpg" />
</div>
''';

      final result = await analyzer.analyze(
        'class.man_img@html',
        chapterHtml,
        baseUrl: 'https://img.example.com/',
      );

      expect(result, isNotNull);
      expect(result, isA<String>());
      final text = result as String;
      expect(text, contains('<img'));
      expect(text, contains('class="man_img"'));
      expect(text, contains('src="https://img.example.com/1.jpg"'));
    });
  });
}
