@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_runtime_native.dart';
import 'package:legado_ios/services/web/chapter_dom_readiness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('capture ignores only unpainted spans and never edits the live DOM', () {
    final runtime = createLegadoJavascriptRuntime(minimal: true);
    addTearDown(runtime.dispose);
    final script = chapterSourceScript('.read-content@p@html');
    final result = runtime.evaluate('''
      (() => {
        function span(text, opacity, w, h, children = 0) {
          return {
            textContent: text, opacity, childElementCount: children,
            getBoundingClientRect() { return {width: w, height: h}; },
            remove() { this.textContent = ''; }
          };
        }
        function root() {
          const nodes = [
            span('甲', '1', 16, 16),
            span('乙', '0.01', 0, 0),
            span('乙', '1', 16, 16),
            span('丙', '0.01', 10, 10),
            span('丁', '1', 0, 0),
            span('戊', '0.01', 0, 0, 1)
          ];
          return {
            querySelectorAll(s) { return s === '.read-content p span' ? nodes : []; },
            cloneNode() { return root(); },
            get outerHTML() { return nodes.map(n => n.textContent).join(''); }
          };
        }
        const document = {documentElement: root()};
        const getComputedStyle = (span) => span;
        const captured = $script;
        return captured + '|' + document.documentElement.outerHTML;
      })()
    ''');
    expect(result.stringResult, '甲乙丙丁戊|甲乙乙丙丁戊');
  });
}
