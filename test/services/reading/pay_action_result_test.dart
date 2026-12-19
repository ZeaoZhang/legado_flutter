import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/reading/pay_action_result.dart';

void main() {
  test('absolute HTTP(S) payAction results open the browser', () {
    final result = PayActionResult.fromRuleValue(
      ' https://pay.example/chapter/1 ',
    );

    expect(result.kind, PayActionResultKind.openUrl);
    expect(result.url, 'https://pay.example/chapter/1');
  });

  test('relative pay URLs resolve against the chapter URL', () {
    final result = PayActionResult.fromRuleValue(
      '/pay/episode/3',
      baseUrl: 'https://source.example/book/chapter/3',
    );

    expect(result.kind, PayActionResultKind.openUrl);
    expect(result.url, 'https://source.example/pay/episode/3');
  });

  test('rootless query pay URLs resolve against the chapter URL', () {
    final result = PayActionResult.fromRuleValue(
      'pay?episode=3',
      baseUrl: 'https://source.example/chapter/3',
    );

    expect(result.kind, PayActionResultKind.openUrl);
    expect(result.url, 'https://source.example/chapter/pay?episode=3');
  });

  test('non-URL truthy text still requests chapter refresh', () {
    final result = PayActionResult.fromRuleValue('chapter unlocked');
    expect(result.kind, PayActionResultKind.refreshChapterList);
  });

  test('JavaScript truthy results refresh the chapter list', () {
    expect(
      PayActionResult.fromRuleValue(true).kind,
      PayActionResultKind.refreshChapterList,
    );
    expect(
      PayActionResult.fromRuleValue(1).kind,
      PayActionResultKind.refreshChapterList,
    );
    expect(
      PayActionResult.fromRuleValue('false').kind,
      PayActionResultKind.refreshChapterList,
    );
    expect(
      PayActionResult.fromRuleValue(<String, Object?>{}).kind,
      PayActionResultKind.refreshChapterList,
    );
  });

  test('falsey results do nothing', () {
    expect(PayActionResult.fromRuleValue(null).kind, PayActionResultKind.none);
    expect(PayActionResult.fromRuleValue(false).kind, PayActionResultKind.none);
    expect(PayActionResult.fromRuleValue(0).kind, PayActionResultKind.none);
    expect(PayActionResult.fromRuleValue('').kind, PayActionResultKind.none);
    expect(
      PayActionResult.fromRuleValue(double.nan).kind,
      PayActionResultKind.none,
    );
  });
}
