@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
