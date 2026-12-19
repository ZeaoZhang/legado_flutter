import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_rule_analyzer.dart';

void main() {
  group('AnalyzeRuleAnalyzer balanced splitting', () {
    test('keeps operators inside JSONPath filters', () {
      final analyzer = AnalyzeRuleAnalyzer(
        r'$.items[?(@.active && @.visible)]&&$.fallback',
      );

      expect(analyzer.splitRule(['&&', '||', '%%']), [
        r'$.items[?(@.active && @.visible)]',
        r'$.fallback',
      ]);
      expect(analyzer.elementsType, '&&');
    });

    test('keeps separators inside quoted CSS attributes', () {
      final analyzer = AnalyzeRuleAnalyzer(
        'a[data-value="user@host.test||backup"]@text',
      );

      expect(analyzer.splitRule(['@']), [
        'a[data-value="user@host.test||backup"]',
        'text',
      ]);
      expect(analyzer.elementsType, '@');
    });

    test('keeps template and JavaScript contents intact', () {
      final template = AnalyzeRuleAnalyzer(
        r'{{java.getString("$.title||$.name")}}||fallback',
      );
      expect(template.splitRule(['&&', '||', '%%']), [
        r'{{java.getString("$.title||$.name")}}',
        'fallback',
      ]);

      final js = AnalyzeRuleAnalyzer(
        '<js>const value = "a||b"; return value;</js>||fallback',
      );
      expect(js.splitRule(['&&', '||', '%%']), [
        '<js>const value = "a||b"; return value;</js>',
        'fallback',
      ]);
    });

    test('keeps logical separators inside ## replacement suffix', () {
      final analyzer = AnalyzeRuleAnalyzer('title@text##a&&b||c##replacement');

      expect(analyzer.splitRule(['&&', '||', '%%']), [
        'title@text##a&&b||c##replacement',
      ]);
      expect(analyzer.elementsType, isEmpty);
    });

    test('splits before ## and keeps the full replacement on the tail', () {
      final analyzer = AnalyzeRuleAnalyzer(
        'a@text&&b@text##pattern&&inside##replacement||tail',
      );

      expect(analyzer.splitRule(['&&', '||', '%%']), [
        'a@text',
        'b@text##pattern&&inside##replacement||tail',
      ]);
      expect(analyzer.elementsType, '&&');
    });

    test('does not treat @get prefix as a selector separator', () {
      final analyzer = AnalyzeRuleAnalyzer('@get:stored@text');

      expect(analyzer.splitRule(['@']), ['@get:stored', 'text']);
    });

    test('does not close a JS block on a quoted closing marker', () {
      final analyzer = AnalyzeRuleAnalyzer(
        '<js>const marker = "</js>||still"; return marker;</js>||fallback',
      );

      expect(analyzer.splitRule(['&&', '||', '%%']), [
        '<js>const marker = "</js>||still"; return marker;</js>',
        'fallback',
      ]);
    });
  });
}
