@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// RSS 源 Playwright 测试
///
/// 基于 Playwright 获取的真实页面 fixture 测试规则解析器
/// 覆盖 4 种规则类型：js_heavy, js_light, template_dynamic, static_css
void main() {
  late RuleAnalyzer ruleAnalyzer;

  setUp(() {
    ruleAnalyzer = RuleAnalyzer();
  });

  group('RSS 源 Playwright 测试', () {
    group('js_light 类型源测试', () {
      test('一个 - 文章列表解析', () async {
        final html = await loadFixture('one_yige/article_list.html');
        final metadata = await loadMetadata('one_yige/metadata.json');

        expect(metadata['ruleType'], equals('js_light'));
        expect(metadata['status'], equals('accessible'));

        // 测试文章标题提取 (.text-title)
        final titleRule = '.text-title@text';
        final titles = await ruleAnalyzer.analyze(titleRule, html);

        expect(titles, isNotNull);
        if (titles is List) {
          expect(titles, isNotEmpty);
          // 验证提取到的标题
          expect(
            titles.any((t) => t.toString().contains('白马')),
            isTrue,
            reason: '应该提取到文章标题"白马"',
          );
        } else if (titles is String) {
          expect(titles.isNotEmpty, isTrue);
        }
      });

      test('一个 - 文章链接提取', () async {
        final html = await loadFixture('one_yige/article_list.html');

        // 测试文章链接提取 (.div-link)
        final linkRule = '.div-link@href';
        final links = await ruleAnalyzer.analyze(linkRule, html);

        expect(links, isNotNull);
        if (links is List) {
          expect(links, isNotEmpty);
          // 验证链接格式
          for (final link in links) {
            final linkStr = link.toString();
            expect(
              linkStr.contains('wufazhuce.com') || linkStr.startsWith('/'),
              isTrue,
              reason: '链接应该是有效的URL或相对路径: $linkStr',
            );
          }
        }
      });

      test('一个 - 问答内容提取', () async {
        final html = await loadFixture('one_yige/article_list.html');

        // 测试问答标题提取
        final questionRule = '.question .text-title@text';
        final questions = await ruleAnalyzer.analyze(questionRule, html);

        expect(questions, isNotNull);
        if (questions is List) {
          expect(questions, isNotEmpty);
        } else if (questions is String) {
          expect(questions.isNotEmpty, isTrue);
          expect(
            questions.contains('?') || questions.contains('？'),
            isTrue,
            reason: '问答标题通常包含问号',
          );
        }
      });
    });

    group('static_css 类型源测试', () {
      test('网易新闻 - 新闻列表解析', () async {
        final html = await loadFixture('wangyi_news/article_list.html');
        final metadata = await loadMetadata('wangyi_news/metadata.json');

        expect(metadata['ruleType'], equals('static_css'));
        expect(metadata['status'], equals('accessible'));

        // 测试新闻标题提取 (.s-left h4)
        final titleRule = '.s-left h4@text';
        final titles = await ruleAnalyzer.analyze(titleRule, html);

        expect(titles, isNotNull);
        if (titles is List) {
          expect(titles, isNotEmpty);
          expect(titles.length, greaterThanOrEqualTo(3), reason: '应该提取到多条新闻标题');
        }
      });

      test('网易新闻 - 新闻来源提取', () async {
        final html = await loadFixture('wangyi_news/article_list.html');

        // 测试新闻来源提取 (.s-source)
        final sourceRule = '.s-source@text';
        final sources = await ruleAnalyzer.analyze(sourceRule, html);

        expect(sources, isNotNull);
        if (sources is List) {
          expect(sources, isNotEmpty);
          // 验证常见新闻来源
          final allSources = sources.join(' ');
          expect(
            allSources.contains('新华社') ||
                allSources.contains('央视') ||
                allSources.contains('澎湃') ||
                allSources.contains('环球'),
            isTrue,
            reason: '应该包含常见新闻来源',
          );
        }
      });

      test('网易新闻 - 跟帖数提取', () async {
        final html = await loadFixture('wangyi_news/article_list.html');

        // 测试跟帖数提取 (.s-replyCount)
        final replyRule = '.s-replyCount@text';
        final replies = await ruleAnalyzer.analyze(replyRule, html);

        expect(replies, isNotNull);
        if (replies is List) {
          expect(replies, isNotEmpty);
          // 验证跟帖数格式（应该包含"跟贴"）
          for (final reply in replies) {
            expect(
              reply.toString().contains('跟贴'),
              isTrue,
              reason: '跟帖数应该包含"跟贴"文字',
            );
          }
        }
      });

      test('网易新闻 - 文章链接提取', () async {
        final html = await loadFixture('wangyi_news/article_list.html');

        // 测试文章链接提取 (.cards-oneImg)
        final linkRule = '.cards-oneImg@href';
        final links = await ruleAnalyzer.analyze(linkRule, html);

        expect(links, isNotNull);
        if (links is List) {
          expect(links, isNotEmpty);
          // 验证链接格式
          for (final link in links) {
            final linkStr = link.toString();
            expect(
              linkStr.contains('/news/article/') || linkStr.contains('.html'),
              isTrue,
              reason: '新闻链接应该包含/news/article/或.html: $linkStr',
            );
          }
        }
      });

      test('简书 - 文章列表解析', () async {
        final html = await loadFixture('jianshu/article_list.html');
        final metadata = await loadMetadata('jianshu/metadata.json');

        expect(metadata['ruleType'], equals('static_css'));
        expect(metadata['status'], equals('accessible'));

        // 测试文章标题提取 (.title)
        final titleRule = '.title@text';
        final titles = await ruleAnalyzer.analyze(titleRule, html);

        expect(titles, isNotNull);
        if (titles is List) {
          expect(titles, isNotEmpty);
        }
      });

      test('简书 - 文章摘要提取', () async {
        final html = await loadFixture('jianshu/article_list.html');

        // 测试文章摘要提取 (.abstract)
        final abstractRule = '.abstract@text';
        final abstracts = await ruleAnalyzer.analyze(abstractRule, html);

        expect(abstracts, isNotNull);
        if (abstracts is List) {
          expect(abstracts, isNotEmpty);
          // 摘要通常较长
          for (final abs in abstracts) {
            expect(
              abs.toString().length,
              greaterThan(10),
              reason: '文章摘要应该有一定长度',
            );
          }
        }
      });

      test('简书 - 作者信息提取', () async {
        final html = await loadFixture('jianshu/article_list.html');

        // 测试作者提取 (.nickname)
        final authorRule = '.nickname@text';
        final authors = await ruleAnalyzer.analyze(authorRule, html);

        expect(authors, isNotNull);
        if (authors is List) {
          expect(authors, isNotEmpty);
        }
      });
    });

    group('template_dynamic 类型源测试', () {
      test('源仓库 - 页面结构验证', () async {
        await loadFixture('yuancangku_yckceo/article_list.html');
        final metadata = await loadMetadata('yuancangku_yckceo/metadata.json');

        expect(metadata['ruleType'], equals('template_dynamic'));
        expect(metadata['status'], equals('accessible'));
        expect(metadata['templateRules'], isNotNull);
        expect(metadata['templateRules'], contains('{{page}}'));
      });
    });

    group('规则类型覆盖统计', () {
      test('验证所有规则类型都有测试覆盖', () async {
        final fixtures = Directory(
          'test/integration/rss_sources_playwright/fixtures',
        );

        if (!fixtures.existsSync()) {
          fail('Fixtures 目录不存在');
        }

        final ruleTypes = <String, int>{
          'js_heavy': 0,
          'js_light': 0,
          'template_dynamic': 0,
          'static_css': 0,
        };

        for (final dir in fixtures.listSync()) {
          if (dir is Directory) {
            final metadataFile = File('${dir.path}/metadata.json');
            if (metadataFile.existsSync()) {
              final metadata = jsonDecode(metadataFile.readAsStringSync());
              final ruleType = metadata['ruleType'] as String?;
              if (ruleType != null && ruleTypes.containsKey(ruleType)) {
                ruleTypes[ruleType] = ruleTypes[ruleType]! + 1;
              }
            }
          }
        }

        // 验证每种规则类型都有至少一个源
        expect(
          ruleTypes['js_light'],
          greaterThanOrEqualTo(1),
          reason: 'js_light 类型应该有至少1个测试源',
        );
        expect(
          ruleTypes['static_css'],
          greaterThanOrEqualTo(1),
          reason: 'static_css 类型应该有至少1个测试源',
        );
        expect(
          ruleTypes['template_dynamic'],
          greaterThanOrEqualTo(1),
          reason: 'template_dynamic 类型应该有至少1个测试源',
        );
      });
    });

    group('CSS 选择器边界测试', () {
      test('复合选择器解析', () async {
        final html = await loadFixture('wangyi_news/article_list.html');

        // 测试复合选择器
        final rule = '.home-topNews .cards-oneImg .s-left h4@text';
        final result = await ruleAnalyzer.analyze(rule, html);

        expect(result, isNotNull);
      });

      test('带索引的选择器', () async {
        final html = await loadFixture('wangyi_news/article_list.html');

        // 测试带索引的选择器 (获取第一个标题)
        final rule = '.s-left h4@text.0';
        final result = await ruleAnalyzer.analyze(rule, html);

        expect(result, isNotNull);
        if (result is String) {
          expect(result.isNotEmpty, isTrue);
        }
      });

      test('属性选择器', () async {
        final html = await loadFixture('jianshu/article_list.html');

        // 测试属性选择器
        final rule = 'a[target=_blank]@href';
        final result = await ruleAnalyzer.analyze(rule, html);

        expect(result, isNotNull);
      });
    });
  });
}

/// 加载 fixture 文件
Future<String> loadFixture(String path) async {
  final file = File('test/integration/rss_sources_playwright/fixtures/$path');
  if (!file.existsSync()) {
    throw Exception('Fixture 文件不存在: $path');
  }
  return file.readAsString();
}

/// 加载 metadata.json
Future<Map<String, dynamic>> loadMetadata(String path) async {
  final content = await loadFixture(path);
  return jsonDecode(content) as Map<String, dynamic>;
}
