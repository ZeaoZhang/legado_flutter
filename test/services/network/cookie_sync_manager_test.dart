import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/network/cookie_sync_manager.dart';

/// CookieSyncManager 单元测试
///
/// 测试 Cookie 双向同步管理器的核心功能
///
/// 注意：WebView 相关功能需要真实平台环境，这里仅测试 HTTP 存储相关功能
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CookieSyncManager', () {
    late CookieSyncManager manager;

    setUp(() {
      manager = CookieSyncManager.instance;
    });

    test('单例模式应返回相同实例', () {
      final instance1 = CookieSyncManager.instance;
      final instance2 = CookieSyncManager.instance;
      expect(identical(instance1, instance2), isTrue);
    });

    test('getCookieString 对未初始化的 URL 应返回 null', () async {
      // 使用一个不太可能存在 Cookie 的随机域名
      final result = await manager.getCookieString(
        'https://random-test-domain-12345.com',
      );
      // 初始状态可能为 null 或空
      expect(result == null || result.isEmpty, isTrue);
    });

    test('saveCookie 应保存 Cookie 到 HTTP 存储', () async {
      const testUrl = 'https://test-cookie-save.example.com';
      const testCookie = 'test_key=test_value; another_key=another_value';

      await manager.saveCookie(testUrl, testCookie);

      // 验证 Cookie 已保存
      final savedCookie = await manager.getCookieString(testUrl);
      expect(savedCookie, isNotNull);
      expect(savedCookie!.contains('test_key=test_value'), isTrue);
      expect(savedCookie.contains('another_key=another_value'), isTrue);

      // 清理
      await manager.clearCookie(testUrl);
    });

    test('clearCookie 应清除指定 URL 的 Cookie', () async {
      // 使用独立的顶级域名，避免与其他测试的父域名 Cookie 冲突
      const testUrl = 'https://cleartest.net';
      const testCookie = 'clear_test=value';

      // 先保存
      await manager.saveCookie(testUrl, testCookie);

      // 验证保存成功
      var savedCookie = await manager.getCookieString(testUrl);
      expect(savedCookie, isNotNull);

      // 清除
      await manager.clearCookie(testUrl);

      // 验证已清除
      savedCookie = await manager.getCookieString(testUrl);
      expect(savedCookie == null || savedCookie.isEmpty, isTrue);
    });

    test('hasCloudflareClearance 对无 cf_clearance 的 URL 应返回 false', () {
      const testUrl = 'https://no-cloudflare.example.com';
      final result = manager.hasCloudflareClearance(testUrl);
      expect(result, isFalse);
    });

    test('saveCookie 应正确合并多次保存的 Cookie', () async {
      const testUrl = 'https://test-cookie-merge.example.com';

      // 第一次保存
      await manager.saveCookie(testUrl, 'key1=value1');

      // 第二次保存（应合并）
      await manager.saveCookie(testUrl, 'key2=value2');

      // 验证合并结果
      final savedCookie = await manager.getCookieString(testUrl);
      expect(savedCookie, isNotNull);
      expect(savedCookie!.contains('key1=value1'), isTrue);
      expect(savedCookie.contains('key2=value2'), isTrue);

      // 清理
      await manager.clearCookie(testUrl);
    });

    test('saveCookie 对同名 Cookie 应覆盖旧值', () async {
      const testUrl = 'https://test-cookie-override.example.com';

      // 第一次保存
      await manager.saveCookie(testUrl, 'same_key=old_value');

      // 第二次保存（同名 Cookie）
      await manager.saveCookie(testUrl, 'same_key=new_value');

      // 验证覆盖结果
      final savedCookie = await manager.getCookieString(testUrl);
      expect(savedCookie, isNotNull);
      expect(savedCookie!.contains('same_key=new_value'), isTrue);
      expect(savedCookie.contains('old_value'), isFalse);

      // 清理
      await manager.clearCookie(testUrl);
    });
  });
}
