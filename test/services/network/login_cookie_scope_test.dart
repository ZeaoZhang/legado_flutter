import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';

void main() {
  late CookieManager manager;
  setUp(() async {
    manager = CookieManager();
    await manager.initialize();
    await manager.clearAll();
  });

  test('原生 Cookie 属性、同名不同路径、真实 www host 和持久化重载', () async {
    const url = 'https://www.scope.test/account/login';
    final expires = DateTime.now().add(const Duration(days: 1));
    final root = CookieData(
      name: 'sid',
      value: 'root',
      domain: 'www.scope.test',
      secure: true,
      expires: expires,
    );
    final account = CookieData(
      name: 'sid',
      value: 'account',
      domain: 'www.scope.test',
      path: '/account',
      secure: true,
      httpOnly: true,
      expires: expires,
    );
    final result = SourceLoginResult(
      cookieDataByUrl: {
        url: [root, account],
      },
    );
    expect(await SourceLoginFlowHelper.persistLoginResult(result), isTrue);
    expect(manager.getCookie(url), 'sid=account; sid=root');
    expect(manager.getCookie('https://www.scope.test/'), 'sid=root');
    expect(manager.getCookie('http://www.scope.test/account'), isNull);
    expect(manager.getCookie('https://scope.test/account'), isNull);
    expect(manager.getCookie('https://other.www.scope.test/account'), isNull);
    await CookieManager.resetInstance();
    manager = CookieManager();
    await manager.initialize();
    expect(manager.getCookie(url), 'sid=account; sid=root');
    expect(manager.cookiesForUrl(url).first.httpOnly, isTrue);
    expect(manager.cookiesForUrl(url).first.path, '/account');
    expect(manager.getCookie('http://www.scope.test/account'), isNull);
    expect(
      await CookieRepository().getCookieByUrl('http://www.scope.test/account'),
      isNull,
    );
  });

  test('会话不混入持久化接口，防护 Cookie 检查遵守路径和 Secure', () async {
    const url = 'https://protection.scope.test/account';
    await manager.saveCookieData([
      CookieData(
        name: 'sid',
        value: 'persistent',
        domain: 'protection.scope.test',
      ),
      CookieData(
        name: 'sid',
        value: 'session',
        domain: 'protection.scope.test',
        sessionOnly: true,
      ),
      CookieData(
        name: 'cf_clearance',
        value: 'valid',
        domain: 'protection.scope.test',
        path: '/account',
        secure: true,
        sessionOnly: true,
      ),
    ]);
    expect(manager.getCookieNoSession(url), isNull);
    expect(manager.cookiesForUrl(url, includeSession: false), isEmpty);
    expect(manager.hasCloudflareClearance(url), isTrue);
    expect(
      manager.hasCloudflareClearance('https://protection.scope.test/'),
      isFalse,
    );
    expect(
      manager.hasCloudflareClearance('http://protection.scope.test/account'),
      isFalse,
    );
    final limited = manager.limitCookieSize(
      "sid=account; sid=root; _ga=${'x' * 100}",
      maxSize: 30,
      preferAuthCookies: true,
    );
    expect(limited, 'sid=account; sid=root');
  });

  test('新快照替换旧认证，删除的 Cookie 不复活', () async {
    const url = 'https://snapshot.scope.test/account';
    await manager.replaceCookie(url, 'sid=old; deleted=old');
    await manager.saveWebViewCookies(url, [
      CookieData(
        name: 'sid',
        value: 'new',
        domain: 'snapshot.scope.test',
        path: '/account',
      ),
    ]);
    expect(manager.getCookie(url), 'sid=new');
    await manager.saveWebViewCookies(url, []);
    expect(manager.getCookie(url), isNull);
    expect(await CookieRepository().getCookieByUrl(url), isNull);
  });

  test('清除域名也清会话 Cookie；重载不恢复会话', () async {
    const url = 'https://session.scope.test/account';
    await manager.saveCookieData([
      CookieData(
        name: 'sid',
        value: 'session',
        domain: 'session.scope.test',
        sessionOnly: true,
      ),
    ]);
    expect(manager.getCookie(url), 'sid=session');
    await CookieManager.resetInstance();
    manager = CookieManager();
    await manager.initialize();
    expect(manager.getCookie(url), isNull);
    manager.saveSessionCookie(url, {'sid': 'old'});
    await manager.clearCookiesForDomain('session.scope.test');
    expect(manager.getCookie(url), isNull);
  });

  test('旧式写入保留结构化记录的属性和未提交的键', () async {
    const url = 'https://merge.scope.test/account/book';
    final expires = DateTime.utc(2099);
    await manager.saveCookieData([
      CookieData(
        name: 'layout',
        value: 'list',
        domain: 'merge.scope.test',
        path: '/account',
        secure: true,
        httpOnly: true,
        expires: expires,
      ),
      CookieData(name: 'locale', value: 'zh', domain: 'merge.scope.test'),
    ]);
    await manager.replaceCookie(url, 'layout=grid');
    await CookieManager.resetInstance();
    manager = CookieManager();
    await manager.initialize();

    final updated = manager
        .cookiesForUrl(url)
        .singleWhere((c) => c.name == 'layout');
    expect(updated.value, 'grid');
    expect(updated.path, '/account');
    expect(updated.secure, isTrue);
    expect(updated.httpOnly, isTrue);
    expect(updated.expires, expires);
    expect(manager.getCookie('https://merge.scope.test/'), 'locale=zh');
  });

  test('Set-Cookie 默认路径、Domain、Secure、Max-Age 删除', () async {
    const url = 'https://scope.test/account/login';
    await manager.saveCookiesFromHeaders({
      'Set-Cookie': ['sid=token; Domain=.scope.test; Secure; HttpOnly'],
    }, url);
    expect(manager.getCookie('https://m.scope.test/account/book'), 'sid=token');
    expect(manager.getCookie('https://m.scope.test/accounting'), isNull);
    expect(manager.getCookie('https://m.scope.test/'), isNull);
    expect(manager.getCookie('http://m.scope.test/account'), isNull);
    await manager.saveCookiesFromHeaders({
      'set-cookie': [
        'sid=; Domain=.scope.test; Path=/account; Max-Age=0; Expires=Wed, 01 Jan 2031 00:00:00 GMT',
      ],
    }, url);
    expect(manager.getCookie('https://m.scope.test/account'), isNull);
  });
}
