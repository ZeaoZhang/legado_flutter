import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/balanced_template_scanner.dart';

void main() {
  test(
    'control keywords, member calls, flags and UTF-16 offsets retain their boundaries',
    () {
      const expressions = [
        r'if ($key_1) /[}}]/gi.test(value)',
        'obj.\u00a0if(1) / 2',
        'obj .\uFEFFwhile(2) / 3',
        'while1(a) / 2',
        'function x(){return /}}/g;} x()',
        r'''"中文}}" + item_2 + /* }} */ 'x' ''',
      ];
      final text = expressions.map((e) => '中文😀{{$e}}').join();
      final matches = BalancedTemplateScanner.find(text);
      expect(matches.map((m) => m.expression), expressions);
      for (final match in matches) {
        expect(
          text.substring(match.start, match.end),
          '{{${match.expression}}}',
        );
      }
    },
  );
}
