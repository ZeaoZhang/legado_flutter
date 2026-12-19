import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';

void main() {
  group('RSS Source Import Integration Tests', () {
    test('应该正确导入 example/rss_1.json (单个订阅源,驼峰字段)', () {
      // 模拟 example/rss_1.json 的内容
      final jsonString = '''
{
  "articleStyle": 0,
  "customOrder": 0,
  "enableJs": true,
  "enabled": true,
  "enabledCookieJar": true,
  "lastUpdateTime": 0,
  "loadWithBaseUrl": true,
  "singleUrl": true,
  "sourceGroup": "1",
  "sourceIcon": "",
  "sourceName": "源仓库(官方纯净)",
  "sourceUrl": "http://yckceo.vip"
}
''';

      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final normalized = RssSourceCompat.normalizeMap(map);
      final source = RssSource.fromJson(normalized);

      expect(source.sourceUrl, 'http://yckceo.vip');
      expect(source.sourceName, '源仓库(官方纯净)');
      expect(source.enabled, true);
      expect(source.enableJs, true);
      expect(source.enabledCookieJar, true);
      expect(source.singleUrl, true);
      expect(source.sourceGroup, '1');
      expect(source.customOrder, 0);
      expect(source.articleStyle, 0);
    });

    test('应该正确导入多个订阅源数组(驼峰字段)', () {
      // 模拟 example/rss_48.json 的部分内容
      final jsonString = '''
[
  {
    "sourceUrl": "http://example1.com",
    "sourceName": "源1",
    "enabled": true,
    "enableJs": false,
    "customOrder": 1
  },
  {
    "sourceUrl": "http://example2.com",
    "sourceName": "源2",
    "enabled": false,
    "enableJs": true,
    "customOrder": 2
  }
]
''';

      final jsonList = jsonDecode(jsonString) as List<dynamic>;
      final sources = jsonList.map((json) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMap(map);
        return RssSource.fromJson(normalized);
      }).toList();

      expect(sources.length, 2);

      expect(sources[0].sourceUrl, 'http://example1.com');
      expect(sources[0].sourceName, '源1');
      expect(sources[0].enabled, true);
      expect(sources[0].enableJs, false);
      expect(sources[0].customOrder, 1);

      expect(sources[1].sourceUrl, 'http://example2.com');
      expect(sources[1].sourceName, '源2');
      expect(sources[1].enabled, false);
      expect(sources[1].enableJs, true);
      expect(sources[1].customOrder, 2);
    });

    test('应该正确导入下划线字段的订阅源(向后兼容)', () {
      // 模拟现有 iOS 导出格式
      final jsonString = '''
{
  "source_url": "http://ios-format.com",
  "source_name": "iOS 格式源",
  "enabled": false,
  "enable_js": true,
  "last_update_time": 1700000000000
}
''';

      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final normalized = RssSourceCompat.normalizeMap(map);
      final source = RssSource.fromJson(normalized);

      expect(source.sourceUrl, 'http://ios-format.com');
      expect(source.sourceName, 'iOS 格式源');
      expect(source.enabled, false);
      expect(source.enableJs, true);
      expect(source.lastUpdateTime, 1700000000000);
    });

    test('应该正确导入同步封包格式', () {
      // 模拟 WebDAV 同步封包
      final jsonString = '''
{
  "sync_version": 1,
  "sync_time": 1700000000000,
  "device_id": "test-device",
  "device_name": "Test iPhone",
  "rss_sources": [
    {
      "sourceUrl": "http://sync1.com",
      "sourceName": "同步源1",
      "enabled": true
    },
    {
      "sourceUrl": "http://sync2.com",
      "sourceName": "同步源2",
      "enabled": false
    }
  ],
  "total_count": 2,
  "enabled_count": 1
}
''';

      final payload = jsonDecode(jsonString) as Map<String, dynamic>;

      // 提取 rss_sources 列表
      final rssSources = payload['rss_sources'] as List<dynamic>;
      final sources = rssSources.map((json) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMap(map);
        return RssSource.fromJson(normalized);
      }).toList();

      expect(sources.length, 2);
      expect(sources[0].sourceUrl, 'http://sync1.com');
      expect(sources[0].sourceName, '同步源1');
      expect(sources[0].enabled, true);
      expect(sources[1].sourceUrl, 'http://sync2.com');
      expect(sources[1].sourceName, '同步源2');
      expect(sources[1].enabled, false);
    });

    test('应该正确处理混合命名的订阅源', () {
      // 测试同时包含驼峰和下划线字段的情况
      final jsonString = '''
{
  "sourceUrl": "http://mixed.com",
  "source_name": "混合命名源",
  "enableJs": true,
  "enabled_cookie_jar": false,
  "lastUpdateTime": 1234567890,
  "custom_order": 5
}
''';

      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final normalized = RssSourceCompat.normalizeMap(map);
      final source = RssSource.fromJson(normalized);

      expect(source.sourceUrl, 'http://mixed.com');
      expect(source.sourceName, '混合命名源');
      expect(source.enableJs, true);
      expect(source.enabledCookieJar, false);
      expect(source.lastUpdateTime, 1234567890);
      expect(source.customOrder, 5);
    });

    test('应该正确处理所有字段类型', () {
      final jsonString = '''
{
  "sourceUrl": "http://complete.com",
  "sourceName": "完整字段测试源",
  "sourceIcon": "icon.png",
  "sourceGroup": "分组A,分组B",
  "sourceComment": "这是注释",
  "enabled": true,
  "enableJs": false,
  "enabledCookieJar": true,
  "lastUpdateTime": 1700000000000,
  "customOrder": 10,
  "singleUrl": false,
  "articleStyle": 1,
  "loadWithBaseUrl": true,
  "ruleArticles": "@css:.article",
  "ruleNextPage": "@css:.next@href",
  "ruleTitle": "@css:.title@text",
  "rulePubDate": "@css:.date@text",
  "ruleDescription": "@css:.desc@text",
  "ruleImage": "@css:img@src",
  "ruleLink": "@css:a@href",
  "ruleContent": "@css:.content@html"
}
''';

      final map = jsonDecode(jsonString) as Map<String, dynamic>;
      final normalized = RssSourceCompat.normalizeMap(map);
      final source = RssSource.fromJson(normalized);

      expect(source.sourceUrl, 'http://complete.com');
      expect(source.sourceName, '完整字段测试源');
      expect(source.sourceIcon, 'icon.png');
      expect(source.sourceGroup, '分组A,分组B');
      expect(source.sourceComment, '这是注释');
      expect(source.enabled, true);
      expect(source.enableJs, false);
      expect(source.enabledCookieJar, true);
      expect(source.lastUpdateTime, 1700000000000);
      expect(source.customOrder, 10);
      expect(source.singleUrl, false);
      expect(source.articleStyle, 1);
      expect(source.loadWithBaseUrl, true);
      expect(source.ruleArticles, '@css:.article');
      expect(source.ruleNextPage, '@css:.next@href');
      expect(source.ruleTitle, '@css:.title@text');
      expect(source.rulePubDate, '@css:.date@text');
      expect(source.ruleDescription, '@css:.desc@text');
      expect(source.ruleImage, '@css:img@src');
      expect(source.ruleLink, '@css:a@href');
      expect(source.ruleContent, '@css:.content@html');
    });

    group('Bool 类型兼容性测试 (Android 导出格式)', () {
      test('应该正确导入 bool=0/1 数值格式', () {
        // 模拟 Android 端导出的 JSON，bool 使用 0/1
        final jsonString = '''
{
  "sourceUrl": "http://android-bool-int.com",
  "sourceName": "Android数值bool源",
  "enabled": 1,
  "enableJs": 0,
  "enabledCookieJar": 1,
  "singleUrl": 0,
  "loadWithBaseUrl": 1,
  "lastUpdateTime": 1700000000000,
  "customOrder": 5,
  "articleStyle": 2
}
''';

        final map = jsonDecode(jsonString) as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        expect(source.sourceUrl, 'http://android-bool-int.com');
        expect(source.sourceName, 'Android数值bool源');
        expect(source.enabled, true);
        expect(source.enableJs, false);
        expect(source.enabledCookieJar, true);
        expect(source.singleUrl, false);
        expect(source.loadWithBaseUrl, true);
        expect(source.lastUpdateTime, 1700000000000);
        expect(source.customOrder, 5);
        expect(source.articleStyle, 2);
      });

      test('应该正确导入 bool="0"/"1" 字符串格式', () {
        final jsonString = '''
{
  "sourceUrl": "http://android-bool-string.com",
  "sourceName": "Android字符串bool源",
  "enabled": "1",
  "enableJs": "0",
  "enabledCookieJar": "1",
  "singleUrl": "0",
  "loadWithBaseUrl": "1"
}
''';

        final map = jsonDecode(jsonString) as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        expect(source.sourceUrl, 'http://android-bool-string.com');
        expect(source.enabled, true);
        expect(source.enableJs, false);
        expect(source.enabledCookieJar, true);
        expect(source.singleUrl, false);
        expect(source.loadWithBaseUrl, true);
      });

      test('应该正确导入 bool="true"/"false" 字符串格式', () {
        final jsonString = '''
{
  "sourceUrl": "http://bool-true-false.com",
  "sourceName": "真假字符串bool源",
  "enabled": "true",
  "enableJs": "false",
  "enabledCookieJar": "TRUE",
  "singleUrl": "FALSE",
  "loadWithBaseUrl": "True"
}
''';

        final map = jsonDecode(jsonString) as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        expect(source.sourceUrl, 'http://bool-true-false.com');
        expect(source.enabled, true);
        expect(source.enableJs, false);
        expect(source.enabledCookieJar, true);
        expect(source.singleUrl, false);
        expect(source.loadWithBaseUrl, true);
      });

      test('应该正确导入同步封包中 bool=0/1 的数据', () {
        final jsonString = '''
{
  "sync_version": 1,
  "sync_time": 1700000000000,
  "device_id": "android-device",
  "device_name": "Android Phone",
  "rss_sources": [
    {
      "sourceUrl": "http://sync-bool-1.com",
      "sourceName": "同步源1",
      "enabled": 1,
      "enableJs": 0
    },
    {
      "sourceUrl": "http://sync-bool-2.com",
      "sourceName": "同步源2",
      "enabled": "0",
      "enableJs": "1"
    }
  ]
}
''';

        final payload = jsonDecode(jsonString) as Map<String, dynamic>;
        final normalizedMaps = RssSourceCompat.prepareSources(payload);
        final sources = normalizedMaps
            .map((map) => RssSource.fromJson(map))
            .toList();

        expect(sources.length, 2);

        expect(sources[0].sourceUrl, 'http://sync-bool-1.com');
        expect(sources[0].enabled, true);
        expect(sources[0].enableJs, false);

        expect(sources[1].sourceUrl, 'http://sync-bool-2.com');
        expect(sources[1].enabled, false);
        expect(sources[1].enableJs, true);
      });

      test('应该正确导入数组格式中 bool=0/1 的数据', () {
        final jsonString = '''
[
  {
    "sourceUrl": "http://array-bool-1.com",
    "sourceName": "数组源1",
    "enabled": 1,
    "enableJs": 0,
    "customOrder": "10"
  },
  {
    "sourceUrl": "http://array-bool-2.com",
    "sourceName": "数组源2",
    "enabled": 0,
    "enableJs": 1,
    "customOrder": "20"
  }
]
''';

        final payload = jsonDecode(jsonString);
        final normalizedMaps = RssSourceCompat.prepareSources(payload);
        final sources = normalizedMaps
            .map((map) => RssSource.fromJson(map))
            .toList();

        expect(sources.length, 2);

        expect(sources[0].sourceUrl, 'http://array-bool-1.com');
        expect(sources[0].enabled, true);
        expect(sources[0].enableJs, false);
        expect(sources[0].customOrder, 10);

        expect(sources[1].sourceUrl, 'http://array-bool-2.com');
        expect(sources[1].enabled, false);
        expect(sources[1].enableJs, true);
        expect(sources[1].customOrder, 20);
      });

      test('应该正确处理混合类型的 bool 字段', () {
        // 测试同一个对象中混合不同类型表示的 bool
        final jsonString = '''
{
  "sourceUrl": "http://mixed-bool.com",
  "sourceName": "混合bool类型源",
  "enabled": true,
  "enableJs": 0,
  "enabledCookieJar": "1",
  "singleUrl": "false",
  "loadWithBaseUrl": 1
}
''';

        final map = jsonDecode(jsonString) as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        expect(source.enabled, true);
        expect(source.enableJs, false);
        expect(source.enabledCookieJar, true);
        expect(source.singleUrl, false);
        expect(source.loadWithBaseUrl, true);
      });
    });
  });
}
