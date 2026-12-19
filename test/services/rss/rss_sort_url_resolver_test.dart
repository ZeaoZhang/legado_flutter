import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/rss/rss_sort_url_resolver.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RssSortUrlResolver', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'executes sourceComment variables for Legado JS sortUrl rules',
      () async {
        const source = RssSource(
          sourceUrl: 'MissAV',
          sourceName: 'MissAV',
          sourceComment: 'host="https://www.missav2.icu/cn"',
          sortUrl:
              '<js>\n'
              'eval(String(source.sourceComment))\n'
              'result=`\n'
              '本日::\${host}/today-hot?page={{page}}\n'
              '搜索::\${host}/search/{{source.getVariable()}}\n'
              '`\n'
              '</js>',
        );

        final entries = await RssSortUrlResolver.instance.resolve(source);

        expect(entries, hasLength(2));
        expect(entries[0].name, '本日');
        expect(
          entries[0].url,
          'https://www.missav2.icu/cn/today-hot?page={{page}}',
        );
        expect(entries[1].name, '搜索');
        expect(
          entries[1].url,
          'https://www.missav2.icu/cn/search/{{source.getVariable()}}',
        );
      },
    );
  });
}
