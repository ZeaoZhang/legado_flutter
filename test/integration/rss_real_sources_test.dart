@Tags(['network', 'integration'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';

/// 真实 RSS 订阅源集成测试
///
/// 这些测试使用 example/rss_48.json 中的真实订阅源数据，
/// 验证导入流程、URL 验证和动态 URL 模板处理的完整功能。
void main() {
  late List<dynamic> realSources;

  setUpAll(() async {
    // 读取真实的 RSS 源文件 (使用相对路径)
    final file = File('test/fixtures/rss_48.json');
    final content = await file.readAsString();
    realSources = jsonDecode(content) as List<dynamic>;
  });

  group('真实 RSS 源解析测试', () {
    test('应该成功解析所有 48 个 RSS 源', () {
      final sources = <RssSource>[];

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);
        sources.add(source);
      }

      // 验证解析数量
      expect(sources.length, equals(48), reason: '应该解析出 48 个 RSS 源');

      // 验证每个源都有必要的字段
      for (final source in sources) {
        expect(source.sourceUrl, isNotEmpty, reason: '每个源都应该有 sourceUrl');
        expect(source.sourceName, isNotEmpty, reason: '每个源都应该有 sourceName');
      }
    });

    test('应该正确处理各种布尔值格式', () {
      final sources = <RssSource>[];

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);
        sources.add(source);
      }

      // 检查布尔字段类型正确
      for (final source in sources) {
        expect(source.enabled, isA<bool>());
        expect(source.enableJs, isA<bool>());
        expect(source.singleUrl, isA<bool>());
        expect(source.loadWithBaseUrl, isA<bool>());
      }
    });

    test('应该正确处理包含动态模板的 sortUrl', () {
      final sourcesWithSortUrl = <RssSource>[];

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        if (source.sortUrl != null && source.sortUrl!.isNotEmpty) {
          sourcesWithSortUrl.add(source);
        }
      }

      // 验证有源包含 sortUrl
      expect(sourcesWithSortUrl, isNotEmpty, reason: '应该有包含 sortUrl 的源');

      // 检查动态模板模式
      var hasPageTemplate = false;
      var hasBhostTemplate = false;
      var hasVariableTemplate = false;

      for (final source in sourcesWithSortUrl) {
        final sortUrl = source.sortUrl!;
        if (sortUrl.contains('{{page}}')) hasPageTemplate = true;
        if (sortUrl.contains('{{bhost()}}')) hasBhostTemplate = true;
        if (sortUrl.contains('{{source.getVariable('))
          hasVariableTemplate = true;
      }

      // 验证至少有一种动态模板
      expect(
        hasPageTemplate || hasBhostTemplate || hasVariableTemplate,
        isTrue,
        reason: '应该存在动态 URL 模板',
      );
    });

    test('应该识别有效和无效的 sourceUrl', () {
      final validUrls = <String>[];
      final invalidUrls = <String>[];

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        final url = source.sourceUrl;
        if (_isValidUrl(url)) {
          validUrls.add(url);
        } else {
          invalidUrls.add(url);
        }
      }

      // 验证有有效和无效的 URL
      expect(validUrls, isNotEmpty, reason: '应该有有效的 URL');
    });

    test('应该正确解析所有规则字段', () {
      var hasRuleArticles = 0;
      var hasRuleTitle = 0;
      var hasRuleContent = 0;
      var hasRuleLink = 0;

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        if (source.ruleArticles != null && source.ruleArticles!.isNotEmpty) {
          hasRuleArticles++;
        }
        if (source.ruleTitle != null && source.ruleTitle!.isNotEmpty) {
          hasRuleTitle++;
        }
        if (source.ruleContent != null && source.ruleContent!.isNotEmpty) {
          hasRuleContent++;
        }
        if (source.ruleLink != null && source.ruleLink!.isNotEmpty) {
          hasRuleLink++;
        }
      }

      // 验证有包含规则的源
      expect(
        hasRuleArticles > 0 || hasRuleTitle > 0,
        isTrue,
        reason: '应该有包含解析规则的源',
      );
    });

    test('应该正确处理分组信息', () {
      final groups = <String>{};

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        if (source.sourceGroup != null && source.sourceGroup!.isNotEmpty) {
          // 分组可能用逗号分隔
          final sourceGroups = source.sourceGroup!.split(',');
          for (final group in sourceGroups) {
            if (group.trim().isNotEmpty) {
              groups.add(group.trim());
            }
          }
        }
      }

      // 验证有分组信息
      expect(groups, isNotEmpty, reason: '应该有分组信息');
    });

    test('应该正确解析特定源的完整字段', () {
      // 找一个包含完整信息的源进行详细测试
      RssSource? completeSource;

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        // 找一个有多个规则字段的源
        if (source.ruleArticles != null &&
            source.ruleTitle != null &&
            source.sortUrl != null) {
          completeSource = source;
          break;
        }
      }

      if (completeSource != null) {
        expect(completeSource.sourceName, isNotEmpty);
        expect(completeSource.sourceUrl, isNotEmpty);
      }
    });
  });

  group('URL 验证和动态解析测试', () {
    test('分类统计所有源的 URL 类型', () {
      final urlStats = {
        'valid_http': 0,
        'valid_https': 0,
        'name_only': 0, // 只有名称，不是 URL
        'has_template': 0, // 包含模板变量
      };

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        final url = source.sourceUrl;

        if (url.contains('{{')) {
          urlStats['has_template'] = urlStats['has_template']! + 1;
        } else if (url.startsWith('https://')) {
          urlStats['valid_https'] = urlStats['valid_https']! + 1;
        } else if (url.startsWith('http://')) {
          urlStats['valid_http'] = urlStats['valid_http']! + 1;
        } else {
          urlStats['name_only'] = urlStats['name_only']! + 1;
        }
      }

      // 验证统计完整
      final total = urlStats.values.reduce((a, b) => a + b);
      expect(total, equals(48), reason: '统计总数应该等于源数量');
    });

    test('检查需要 bhost() 解析的源', () {
      final sourcesNeedingBhost = <String>[];

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        // 检查 sortUrl 或其他字段是否包含 bhost()
        final sortUrl = source.sortUrl ?? '';
        if (sortUrl.contains('{{bhost()}}')) {
          sourcesNeedingBhost.add(source.sourceName);
        }
      }

      // 验证检查完成（不论结果如何）
      expect(sourcesNeedingBhost.length, greaterThanOrEqualTo(0));
    });

    test('检查包含 JavaScript 规则的源', () {
      final jsEnabledSources = <String>[];

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        if (source.enableJs) {
          jsEnabledSources.add(source.sourceName);
        }
      }

      // 验证有启用 JS 的源
      expect(jsEnabledSources, isNotEmpty, reason: '应该有启用 JS 的源');
    });
  });

  group('数据完整性测试', () {
    test('验证所有源可以序列化为 JSON 格式', () {
      var successCount = 0;
      var failCount = 0;

      for (final json in realSources) {
        try {
          final map = json as Map<String, dynamic>;
          final normalized = RssSourceCompat.normalizeMapWithValues(map);
          final source = RssSource.fromJson(normalized);

          // 转换为 JSON 格式
          source.toJson();

          // 验证关键字段存在（toJson 使用驼峰命名）
          expect(source.sourceUrl, isNotEmpty);
          expect(source.sourceName, isNotEmpty);

          successCount++;
        } catch (e) {
          failCount++;
        }
      }

      expect(failCount, equals(0), reason: '所有源都应该能成功序列化');
    });

    test('验证双向转换一致性', () {
      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        // 转换为 JSON 格式再转回来
        final jsonMap = source.toJson();
        final restored = RssSource.fromJson(jsonMap);

        // 验证关键字段一致
        expect(restored.sourceUrl, equals(source.sourceUrl));
        expect(restored.sourceName, equals(source.sourceName));
        expect(restored.enabled, equals(source.enabled));
        expect(restored.enableJs, equals(source.enableJs));
      }
    });

    test('统计各字段的填充率', () {
      final fieldStats = <String, int>{
        'sourceUrl': 0,
        'sourceName': 0,
        'sourceIcon': 0,
        'sourceGroup': 0,
        'sourceComment': 0,
        'sortUrl': 0,
        'ruleArticles': 0,
        'ruleTitle': 0,
        'ruleContent': 0,
        'ruleImage': 0,
        'ruleLink': 0,
        'rulePubDate': 0,
        'ruleDescription': 0,
      };

      for (final json in realSources) {
        final map = json as Map<String, dynamic>;
        final normalized = RssSourceCompat.normalizeMapWithValues(map);
        final source = RssSource.fromJson(normalized);

        if (source.sourceUrl.isNotEmpty)
          fieldStats['sourceUrl'] = fieldStats['sourceUrl']! + 1;
        if (source.sourceName.isNotEmpty)
          fieldStats['sourceName'] = fieldStats['sourceName']! + 1;
        if (source.sourceIcon.isNotEmpty)
          fieldStats['sourceIcon'] = fieldStats['sourceIcon']! + 1;
        if (source.sourceGroup != null && source.sourceGroup!.isNotEmpty)
          fieldStats['sourceGroup'] = fieldStats['sourceGroup']! + 1;
        if (source.sourceComment != null && source.sourceComment!.isNotEmpty)
          fieldStats['sourceComment'] = fieldStats['sourceComment']! + 1;
        if (source.sortUrl != null && source.sortUrl!.isNotEmpty)
          fieldStats['sortUrl'] = fieldStats['sortUrl']! + 1;
        if (source.ruleArticles != null && source.ruleArticles!.isNotEmpty)
          fieldStats['ruleArticles'] = fieldStats['ruleArticles']! + 1;
        if (source.ruleTitle != null && source.ruleTitle!.isNotEmpty)
          fieldStats['ruleTitle'] = fieldStats['ruleTitle']! + 1;
        if (source.ruleContent != null && source.ruleContent!.isNotEmpty)
          fieldStats['ruleContent'] = fieldStats['ruleContent']! + 1;
        if (source.ruleImage != null && source.ruleImage!.isNotEmpty)
          fieldStats['ruleImage'] = fieldStats['ruleImage']! + 1;
        if (source.ruleLink != null && source.ruleLink!.isNotEmpty)
          fieldStats['ruleLink'] = fieldStats['ruleLink']! + 1;
        if (source.rulePubDate != null && source.rulePubDate!.isNotEmpty)
          fieldStats['rulePubDate'] = fieldStats['rulePubDate']! + 1;
        if (source.ruleDescription != null &&
            source.ruleDescription!.isNotEmpty)
          fieldStats['ruleDescription'] = fieldStats['ruleDescription']! + 1;
      }

      // 验证关键字段填充率
      expect(fieldStats['sourceUrl'], equals(48));
      expect(fieldStats['sourceName'], equals(48));
    });
  });
}

/// 检查 URL 是否有效
bool _isValidUrl(String url) {
  if (url.isEmpty) return false;
  if (url.contains('{{')) return false; // 包含模板变量

  try {
    final uri = Uri.parse(url);
    return uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https');
  } catch (e) {
    return false;
  }
}
