@Tags(['js'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  group('RuleAnalyzer analyzeSync CSS 属性对齐测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('@all 规则应返回 outerHtml，兼容 java.getString 同步调用', () {
      const html =
          '<div class="player-wrap"><script>var player={"url":"https://cdn.example.com/play.m3u8"};</script><span>播放器</span></div>';

      final result = analyzer.analyzeSync(
        '.player-wrap@all',
        html,
        baseUrl: 'https://example.com/vodplay/1-1.html',
      );

      expect(result, isNotNull);
      expect(result.toString(), contains('player-wrap'));
      expect(result.toString(), contains('play.m3u8'));
    });

    test('@textNodes 规则应仅提取直属文本节点', () {
      const html = '<div class="chapter">前缀<span>中间</span>后缀</div>';

      final result = analyzer.analyzeSync('.chapter@textNodes', html);

      expect(result, equals('前缀\n后缀'));
    });
    test(
      'sync ### replacement returns first match fragment and expands groups',
      () async {
        const html = '<div class="value">prefix 123 suffix</div>';
        const rule = r'.value@text##(\d+)##$1###';

        expect(analyzer.analyzeSync(rule, html), '123');
        expect(await analyzer.analyze(rule, html), '123');
      },
    );

    test('sync XPath rules execute with direct text and base URL resolution', () {
      const html =
          '<div><span>first</span><span>second</span><a href="/chapter/1">link</a></div>';

      expect(analyzer.analyzeSync('//span/text()', html), ['first', 'second']);
      expect(analyzer.analyzeSync('@XPath://span/text()', html), [
        'first',
        'second',
      ]);
      expect(
        analyzer.analyzeSync(
          '@XPath://a/@href',
          html,
          baseUrl: 'https://source.example/book/1',
        ),
        ['https://source.example/chapter/1'],
      );
    });

    test('JsBridge java.getString and getStringList use sync XPath', () {
      final bridge = JsBridge();
      const html = '<div><span>first</span><span>second</span></div>';

      expect(
        bridge.handleCallSync('java.getString', ['//span/text()', html]),
        'first',
      );
      expect(
        bridge.handleCallSync('java.getStringList', ['//span/text()', html]),
        ['first', 'second'],
      );
    });

    test('JsBridge exposes Legacy allInOne Regex capture groups', () async {
      final bridge = JsBridge();
      const regex = '  :([A-Z]+)-(\\d+)';
      const html = '<div>AB-12</div><div>CD-34</div>';
      const expected = [
        ['AB-12', 'AB', '12'],
        ['CD-34', 'CD', '34'],
      ];

      expect(bridge.handleCallSync('java.getElement', [regex, 'AB-12']), [
        'AB-12',
        'AB',
        '12',
      ]);
      expect(
        jsonDecode(
          bridge.handleCallSync('getElements', [html, regex]) as String,
        ),
        expected,
      );
      expect(
        jsonDecode(
          await bridge.handleCall('getElements', [html, regex]) as String,
        ),
        expected,
      );
    });
  });
}
