@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer 复合规则 href@js 测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('href@js: 中 JS 应拿到原始 href（不应提前绝对化）', () async {
      const html = '''
<div class="article">
  <h6><a href="/article/135520.html">title</a></h6>
</div>
''';

      final hrefResolved = await analyzer.analyze(
        'h6@a@href',
        html,
        baseUrl: 'https://m.yruan.com',
      );
      expect(hrefResolved, equals('https://m.yruan.com/article/135520.html'));

      final hrefWithJs = await analyzer.analyze(
        "h6@a@href@js:'https://www.yruan.com'+result",
        html,
        baseUrl: 'https://m.yruan.com',
      );
      expect(hrefWithJs, equals('https://www.yruan.com/article/135520.html'));
    });

    test('href@js: 中 JS regex 不匹配时，应返回 null 而不是抛异常', () async {
      const html = '''
<div class="article">
  <h6><a href="/article/135520.html">title</a></h6>
</div>
''';

      final result = await analyzer.analyze(
        r'h6@a@href@js:result.match(/html\/(\d+)\//)[1]',
        html,
        baseUrl: 'https://m.yruan.com',
      );

      expect(result, isNull);
    });
  });
}
