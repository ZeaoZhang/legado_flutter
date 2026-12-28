import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/web/chapter_dom_readiness.dart';

void main() {
  const rule = '.read-content@p@html';
  final chapter = '正文段落。' * 220;
  test('only simple paragraph selectors allow hidden-span filtering', () {
    expect(chapterParagraphSelector(rule), '.read-content');
    expect(chapterParagraphSelector('#article@p@text'), '#article');
    for (final unsupported in [
      null,
      'body',
      'p@text',
      '.read-content@p@html##广告',
      '.read-content@p@html\n@js:result',
      '#id[title]@p@text',
      "a');alert(1);//@p@text",
      'class.list@a@text',
    ]) {
      expect(chapterParagraphSelector(unsupported), isNull);
      expect(
        chapterSourceScript(unsupported),
        'document.documentElement.outerHTML',
      );
    }
  });

  testWidgets('capture includes paragraphs appended after a stable preview', (
    t,
  ) async {
    var body = '<p>$chapter</p>' * 6;
    String? captured;
    final pending =
        waitForWebViewSource(
          delayTime: Duration.zero,
          isFinished: () => false,
        ).then((ready) {
          if (ready) captured = body;
        });
    await t.pump(const Duration(milliseconds: 500));
    expect(captured, isNull);
    body += '<p>本章完</p>';
    await t.pump(const Duration(milliseconds: 500));
    await pending;
    expect(captured, endsWith('<p>本章完</p>'));
  });

  testWidgets('custom delay extends the full settling window', (t) async {
    var ready = false;
    final pending = waitForWebViewSource(
      delayTime: const Duration(milliseconds: 420),
      isFinished: () => false,
    ).then((value) => ready = value);
    await t.pump(const Duration(milliseconds: 1419));
    expect(ready, isFalse);
    await t.pump(const Duration(milliseconds: 1));
    expect(await pending, isTrue);
  });

  testWidgets('cancelled or superseded loads cannot capture a reused view', (
    t,
  ) async {
    var finished = false;
    final pending = waitForWebViewSource(
      delayTime: Duration.zero,
      isFinished: () => finished,
    );
    await t.pump(const Duration(milliseconds: 240));
    finished = true;
    await t.pump(const Duration(milliseconds: 760));
    expect(await pending, isFalse);
  });
}
