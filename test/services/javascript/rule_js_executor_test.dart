import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RSS source JS object exposes Legado camelCase aliases', () async {
    const source = RssSource(
      sourceUrl: 'MissAV',
      sourceName: 'MissAV',
      sourceComment: 'host="https://www.missav2.icu/cn"',
    );
    final executor = RuleJsExecutor();

    final result = await executor.execute(
      'source.sourceUrl + "|" + source.sourceName + "|" + source.sourceComment',
      const RuleContext(rssSource: source),
    );

    expect(result, 'MissAV|MissAV|host="https://www.missav2.icu/cn"');
    executor.dispose();
  });
}
