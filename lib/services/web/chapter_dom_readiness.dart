import 'dart:convert';

/// Restrict hidden-span filtering to explicit paragraph selectors.
/// Never evaluate a source's rule as JavaScript.
final _paragraphRule = RegExp(r'^([.#][a-zA-Z_][\w-]{0,79})@p@(?:text|html)$');

String? chapterParagraphSelector(String? rule) =>
    rule == null ? null : _paragraphRule.firstMatch(rule.trim())?[1];

/// A WebView can include unpainted glyphs in both innerText and outerHTML.
/// Filter only zero-size transparent leaf spans inside the selected paragraphs.
/// Use a detached copy so the live page and any other rules are untouched.
String chapterSourceScript(String? rule) {
  const original = 'document.documentElement.outerHTML';
  final selector = chapterParagraphSelector(rule);
  if (selector == null) return original;
  return '''
(() => {
  const root = document.documentElement;
  try {
    const selector = ${jsonEncode('$selector p span')};
    const nodes = root.querySelectorAll(selector);
    const hidden = [];
    for (let i = 0; i < nodes.length; i++) {
      const span = nodes[i];
      if (span.childElementCount || !span.textContent.trim()) continue;
      const style = getComputedStyle(span);
      if (Number(style.opacity) > 0.02) continue;
      const box = span.getBoundingClientRect();
      if (box.width === 0 && box.height === 0) hidden.push(i);
    }
    if (hidden.length) {
      const copy = root.cloneNode(true);
      const targets = copy.querySelectorAll(selector);
      if (targets.length === nodes.length) {
        for (const i of hidden) targets[i].remove();
        return copy.outerHTML;
      }
    }
  } catch (_) {}
  return root.outerHTML;
})()
''';
}

/// A stable DOM can still be a preview awaiting a delayed chapter response.
/// Recheck ownership after settling: a redirect or cancellation may have won.
Future<bool> waitForWebViewSource({
  required Duration delayTime,
  required bool Function() isFinished,
}) async {
  await Future<void>.delayed(const Duration(seconds: 1) + delayTime);
  return !isFinished();
}
