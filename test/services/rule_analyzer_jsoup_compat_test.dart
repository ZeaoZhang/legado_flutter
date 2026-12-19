@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  group('RuleAnalyzer JSoup selector compatibility', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    const html = '''
      <div class="item" data-code="foo">Own<span>Child</span></div>
      <div class="item" data-code="bar">Other<span>Own Child</span></div>
      <a href="/book/1.html">Book one</a>
      <a href="/book/2.txt">Book two</a>
    ''';

    test(
      'attribute regex supports JS regex alternation and quantifiers',
      () async {
        final result = await analyzer.analyze(
          r'@css: .item[data-code~="^(foo|bar)?$"]@text',
          html,
        );

        expect(result, ['OwnChild', 'OtherOwn Child']);
      },
    );

    test(
      ':matches searches descendant text and :matchesOwn uses own text',
      () async {
        final descendantMatch = await analyzer.analyze(
          r'@css: .item:matches(^OwnChild$)@text',
          html,
        );
        final ownTextMatch = await analyzer.analyze(
          r'@css: .item:matchesOwn(^Own$)@text',
          html,
        );

        expect(descendantMatch, 'OwnChild');
        expect(ownTextMatch, 'OwnChild');
      },
    );

    test(
      'sync and async percent rules interleave uneven result lists',
      () async {
        const source =
            '<i class="name">A</i><i class="name">B</i>'
            '<a class="url" href="/a">A</a>';
        const rule = '.name@text%%.url@href';
        const expected = ['A', '/a', 'B'];

        expect(await analyzer.analyze(rule, source), expected);
        expect(analyzer.analyzeSync(rule, source), expected);
      },
    );

    test('sync and async percent rules keep full row alternation', () async {
      const source =
          '<i class="name">A</i><i class="name">B</i>'
          '<a class="url" href="/a">A</a><a class="url" href="/b">B</a>';
      const rule = '.name@text%%.url@href';
      const expected = ['A', '/a', 'B', '/b'];

      expect(await analyzer.analyze(rule, source), expected);
      expect(analyzer.analyzeSync(rule, source), expected);
    });
  });
}
