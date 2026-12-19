@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hashbang tocUrl 可通过纯 JS init 生成真实目录 URL', () async {
    const initRule = '''<js>
var bookId=java.get('bid');
var encryptKey="00000000000000000000000000000000",user_id="100000001",timestamp=parseInt((new Date).getTime()/1e3);
var o=bookId+timestamp+user_id+encryptKey;
var sign=java.md5Encode(o);
var list={'turl':'https://ocean.shuqireader.com/api/bcspub/qswebapi/book/chapterlist?_=&bookId='+bookId+'&user_id=test-only&sign='+sign+'&timestamp='+timestamp};list
</js>''';

    final source = BookSource(
      bookSourceUrl: 'http://xiaoshuo.uc.cn#yc1101',
      bookSourceName: '㊣ UC小说 #一程1101',
      enabledCookieJar: false,
      ruleBookInfo: BookInfoRule(init: initRule, tocUrl: 'turl'),
    );

    final analyzer = RuleAnalyzer()..putVariable('bid', '7866495');
    final engine = BookSourceEngine(ruleAnalyzer: analyzer);

    const hashbangBookUrl = 'http://xiaoshuo.uc.cn/#!/ct/cover/bid/7866495';
    final tocUrl = await engine.tryBuildTocUrlFromPureJsInitForTesting(
      source,
      hashbangBookUrl,
    );

    expect(tocUrl, isNotNull);
    expect(
      tocUrl,
      contains('ocean.shuqireader.com/api/bcspub/qswebapi/book/chapterlist'),
    );
    expect(tocUrl, contains('bookId=7866495'));
  });
}
