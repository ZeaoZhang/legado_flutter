@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('静态分类按可用规则计数，忽略缺少标题或链接的条目', () async {
    final service = BookSourceExploreService();
    final source = BookSource(
      bookSourceUrl: 'https://example.com',
      bookSourceName: '静态书源',
      exploreUrl: '新书::/recent&&无链接::\n热门::/popular',
    );
    final rules = await service.getExploreKindsAsync(source);
    expect(rules.map((rule) => rule.title), ['新书', '热门']);
  });

  test('动态分类缓存过期或主动刷新后不再返回旧内容', () async {
    final service = BookSourceExploreService();
    final source = BookSource(
      bookSourceUrl: 'https://example.com',
      bookSourceName: '动态书源',
      exploreUrl: '@js: kinds()',
    );
    final key = 'explore_kinds_${service.buildExploreKindsKey(source)}';
    SharedPreferences.setMockInitialValues({key: '1\n旧分类::/old'});
    expect(await service.getExploreKindsFromCacheOnly(source), isNull);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, '4102444800000\n新分类::/new');
    expect((await service.getExploreKindsAsync(source)).single.title, '新分类');
    await service.clearExploreKindsCache(source);
    expect(await service.getExploreKindsFromCacheOnly(source), isNull);
  });

  group('BookSourceExploreService - JS discover', () {
    tearDown(() async {
      // 避免不同测试之间共享同一个 JS Runtime 导致状态污染
      await JsEngine.resetInstance();
    });

    test('支持 @js: 且包含顶层 let 声明的 exploreUrl', () async {
      final service = BookSourceExploreService();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
        exploreUrl: '''
@js:
let keys = 1;
JSON.stringify([{ "title": "分类", "url": "/a", "style": 0 }]);
''',
      );

      final rules = await service.getExploreKindsAsync(source);
      expect(rules.length, 1);
      expect(rules.first.title, '分类');
      expect(rules.first.url, '/a');
    });

    test('兼容非标准写法：map([a,b]=>...)（缺少括号的解构参数）', () async {
      final service = BookSourceExploreService();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源-非标准箭头',
        exploreUrl: '''
@js:
var arr = [[1,2],[3,4]];
var title = arr.map([a,b]=>a+b).join(',');
JSON.stringify([{ "title": title, "url": "/a", "style": 0 }]);
''',
      );

      final rules = await service.getExploreKindsAsync(source);
      expect(rules.length, 1);
      expect(rules.first.title, '3,7');
      expect(rules.first.url, '/a');
    });

    test('兼容 cookie.getKey(domain,key)（不应因缺失方法而崩溃）', () async {
      final service = BookSourceExploreService();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源-cookie.getKey',
        exploreUrl: '''
@js:
// 确保测试环境无残留 cookie
cookie.removeCookie("cookie.test");
var sid = cookie.getKey("cookie.test", "sessionid");
JSON.stringify([{ "title": sid ? "has" : "no", "url": "/a", "style": 0 }]);
''',
      );

      final rules = await service.getExploreKindsAsync(source);
      expect(rules.length, 1);
      expect(rules.first.title, 'no');
      expect(rules.first.url, '/a');
    });

    test('兼容 source.getLoginInfoMap()/getKey()（不应因缺失方法而崩溃）', () async {
      final service = BookSourceExploreService();
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源-loginInfoMap',
        exploreUrl: '''
@js:
var k = source.getKey();
var v = source.getLoginInfoMap().get('token');
JSON.stringify([{ "title": (v ? "has" : "no") + ":" + k, "url": "/a", "style": 0 }]);
''',
      );

      final rules = await service.getExploreKindsAsync(source);
      expect(rules.length, 1);
      expect(rules.first.title, 'no:https://example.com');
      expect(rules.first.url, '/a');
    });
  });
}
