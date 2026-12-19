import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';

void main() {
  test('cookie targets include source and scripted login domain variants', () {
    final source = BookSource(
      bookSourceUrl: 'https://m.qidian.com/book/1',
      bookSourceName: '起点测试源',
      enabledCookieJar: false,
      loginUrl:
          'function login(){ java.startBrowserAwait('
          '"https://passport.qidian.com/login","登录"); }',
    );

    final urls = SourceLoginFlowHelper.resolveCookieUrls(source: source);

    expect(
      urls,
      containsAll([
        'https://qidian.com/',
        'https://www.qidian.com/',
        'https://m.qidian.com/',
        'https://passport.qidian.com/',
        'https://www.passport.qidian.com/',
        'https://m.passport.qidian.com/',
      ]),
    );
  });

  test('manual login override also contributes cookie target domains', () {
    final source = BookSource(
      bookSourceUrl: 'https://www.example.com',
      bookSourceName: '测试源',
    );

    final urls = SourceLoginFlowHelper.resolveCookieUrls(
      source: source,
      additionalUrls: const ['https://account.example.net/login'],
    );

    expect(urls, contains('https://example.com/'));
    expect(urls, contains('https://account.example.net/'));
  });
}
