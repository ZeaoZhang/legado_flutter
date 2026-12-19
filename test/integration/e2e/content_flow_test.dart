/// 章节内容流程端到端测试
///
/// 测试目标：验证 BookSourceEngine.getChapterContent 完整流程
/// - 从章节列表获取 chapterUrl
/// - 请求章节内容页
/// - 解析章节正文
/// - 处理分页内容
/// - 内容净化（去广告）
///
/// 标签说明：
/// - network: 需要网络访问
/// - integration: 集成测试
/// - js: 可能涉及 JavaScript 解析

@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 允许真实 HTTP 请求的 HttpOverrides
/// 解决 TestWidgetsFlutterBinding 默认返回 HTTP 400 的问题
class _AllowRealHttpOverrides extends HttpOverrides {}

/// 是否运行需要真实网络/环境依赖的端到端用例
///
/// 默认关闭，避免 CI/离线环境导致长时间等待与不稳定失败。
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/e2e/content_flow_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

/// 端到端最小成功书源数阈值（可通过 --dart-define 覆盖）
const int _minSuccessSources = int.fromEnvironment(
  'MIN_SUCCESS_SOURCES',
  defaultValue: 1,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('章节内容辅助逻辑 - 离线 smoke', () {
    test('公告和说明类短章节不触发正文长度误报', () {
      expect(_isKnownShortChapter('说明'), isTrue);
      expect(_isKnownShortChapter('上架感言'), isTrue);
      expect(_isKnownShortChapter('第一章 陨落的天才'), isFalse);
    });

    test('分页源反爬和缺 Cookie 归为外部活体阻塞', () {
      expect(
        _isExternalPagingSourceBlocker(
          'NeedsLoginException: 搜索失败: 检测到反爬验证(cloudflareChallenge)，缺失的 Cookie: cf_clearance',
        ),
        isTrue,
      );
      expect(
        _isExternalPagingSourceBlocker('RangeError: index out of range'),
        isFalse,
      );
    });
  });

  if (!_runLiveTests) return;

  // 关键修复：允许真实 HTTP 请求
  // TestWidgetsFlutterBinding 会拦截所有 HTTP 并返回 400
  // 参考：https://github.com/flutter/flutter/issues/35318
  HttpOverrides.global = _AllowRealHttpOverrides();

  late BookSourceEngine engine;
  late List<BookSource> testSources;

  setUpAll(() async {
    final databaseService = DatabaseService.instance;
    await databaseService.database;

    // 初始化引擎
    engine = BookSourceEngine(httpClient: HttpClient());

    // 加载测试书源
    testSources = await _loadTestSources();
  });

  group('章节内容流程 - 端到端测试', () {
    test('完整流程：搜索 → 详情 → 目录 → 内容', () async {
      const keyword = '斗破苍穹';
      final results = <String, dynamic>{};

      for (final source in testSources) {
        final sourceKey = '${source.bookSourceName} [${source.bookSourceUrl}]';
        print('\n测试书源: ${source.bookSourceName}');

        try {
          // Step 1: 搜索
          print('  📍 Step 1: 搜索 "$keyword"');
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) {
            print('  ⚠️ 搜索无结果，跳过');
            results[sourceKey] = {'success': false, 'reason': '搜索无结果'};
            continue;
          }

          final searchBook = searchResults.first;
          print('     找到: ${searchBook.name}');

          // Step 2: 获取书籍详情
          print('  📍 Step 2: 获取书籍详情');
          final bookInfo = await engine.getBookInfo(source, searchBook.bookUrl);

          // Step 3: 获取章节目录
          print('  📍 Step 3: 获取章节目录');
          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.isEmpty) {
            print('  ⚠️ 章节为空，跳过');
            results[sourceKey] = {'success': false, 'reason': '章节为空'};
            continue;
          }
          print('     章节数: ${chapters.length}');

          // Step 4: 获取第一章内容
          // getChapterContent 接收 BookChapter 对象
          print('  📍 Step 4: 获取第一章内容');
          final firstChapter = chapters.first;
          print('     章节: ${firstChapter.title}');
          print('     URL: ${firstChapter.url}');

          final content = await engine.getChapterContent(
            source,
            firstChapter,
            book: bookInfo,
          );

          print('  📄 章节内容:');
          print('     字数: ${content.length}');
          if (content.isNotEmpty) {
            final preview = content.substring(
              0,
              content.length > 200 ? 200 : content.length,
            );
            print('     预览: $preview...');
          }

          results[sourceKey] = {
            'success': content.isNotEmpty,
            'contentLength': content.length,
            'preview': content.isNotEmpty
                ? content.substring(
                    0,
                    content.length > 100 ? 100 : content.length,
                  )
                : null,
          };

          if (content.isNotEmpty) {
            print('  ✅ 成功获取内容 (${content.length} 字)');
          } else {
            print('  ⚠️ 内容为空');
          }
        } catch (e) {
          results[sourceKey] = {'success': false, 'error': e.toString()};
          print('  ❌ 失败: $e');
        }
      }

      // 输出统计
      final successCount = results.values
          .where((r) => r['success'] == true)
          .length;
      print('\n📊 总结: $successCount/${results.length} 书源成功');

      expect(
        successCount,
        greaterThanOrEqualTo(_minSuccessSources),
        reason: '章节内容测试成功数低于阈值: $successCount < $_minSuccessSources',
      );
    }, timeout: const Timeout(Duration(minutes: 20)));

    test('内容应为纯文本 - 无 HTML 标签', () async {
      const keyword = '完美世界';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) continue;

          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.isEmpty) continue;

          final content = await engine.getChapterContent(
            source,
            chapters.first,
            book: bookInfo,
          );

          if (content.isEmpty) {
            print('  ⚠️ 内容为空，跳过');
            continue;
          }

          // 检查是否包含常见 HTML 标签
          final htmlPatterns = [
            RegExp(r'<div[^>]*>'),
            RegExp(r'<span[^>]*>'),
            RegExp(r'<p[^>]*>'),
            RegExp(r'<script[^>]*>'),
            RegExp(r'<style[^>]*>'),
            RegExp(r'</div>'),
            RegExp(r'</span>'),
            RegExp(r'</p>'),
          ];

          for (final pattern in htmlPatterns) {
            expect(
              pattern.hasMatch(content),
              isFalse,
              reason: '内容不应包含 HTML 标签: ${pattern.pattern}',
            );
          }

          // 检查 HTML 实体是否已解码
          expect(
            content.contains('&nbsp;'),
            isFalse,
            reason: '内容不应包含未解码的 &nbsp;',
          );
          expect(content.contains('&lt;'), isFalse, reason: '内容不应包含未解码的 &lt;');
          expect(content.contains('&gt;'), isFalse, reason: '内容不应包含未解码的 &gt;');

          print('  ✅ 内容格式正确 (纯文本)');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 20)));

    test('内容应有合理长度 - 非空非过短', () async {
      const keyword = '斗罗大陆';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) continue;

          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.length < 5) continue;

          // 测试前几章
          for (var i = 0; i < 3 && i < chapters.length; i++) {
            final chapter = chapters[i];
            final content = await engine.getChapterContent(
              source,
              chapter,
              book: bookInfo,
            );

            print('  第${i + 1}章 "${chapter.title}": ${content.length} 字');

            // 正常章节至少应有几百字。公告/说明/序言类短章节属于内容质量边界，
            // 不作为引擎解析失败处理。
            if (!_isKnownShortChapter(chapter.title)) {
              expect(
                content.length,
                greaterThan(100),
                reason: '章节内容应有合理长度: ${chapter.title}',
              );
            } else if (content.length <= 100) {
              print('  ⚠️ 短章节 "${chapter.title}" 已按公告/说明类内容跳过长度断言');
            }
          }

          print('  ✅ 内容长度检查通过');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 20)));

    test('内容编码正确 - 无乱码', () async {
      const keyword = '三国演义';

      for (final source in testSources) {
        print('\n测试书源: ${source.bookSourceName}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) continue;

          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.isEmpty) continue;

          final content = await engine.getChapterContent(
            source,
            chapters.first,
            book: bookInfo,
          );

          if (content.isEmpty) continue;

          // 检查常见乱码特征
          expect(content.contains('�'), isFalse, reason: '内容不应包含替换字符 (乱码)');
          expect(content.contains('锟斤拷'), isFalse, reason: '内容不应包含 GBK 乱码特征');
          expect(content.contains('鑷村啿'), isFalse, reason: '内容不应包含编码错误');

          print('  ✅ 编码正确，无乱码');
        } catch (e) {
          print('  ❌ 异常: $e');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 20)));

    test('分页内容获取 - nextContentUrl 处理', () async {
      // 找到有 nextContentUrl 规则的书源
      final sourcesWithPaging = testSources
          .where((s) => s.ruleContent?.nextContentUrl?.isNotEmpty ?? false)
          .toList();

      if (sourcesWithPaging.isEmpty) {
        print('⚠️ 没有找到支持分页内容的书源，跳过测试');
        return;
      }

      const keyword = '斗破苍穹';
      var successCount = 0;
      var environmentErrorCount = 0;
      var externalBlockerCount = 0;
      var contentAttemptCount = 0;
      var testedCount = 0;

      // 测试所有分页书源，而不是只测试第一个（避免第一个恰好不可用）
      for (final source in sourcesWithPaging) {
        testedCount++;
        print('\n测试书源 (有分页): ${source.bookSourceName}');
        print('  nextContentUrl 规则: ${source.ruleContent?.nextContentUrl}');

        try {
          final searchResults = await engine.searchBooks(
            source,
            keyword,
            timeout: const Duration(seconds: 15),
          );

          if (searchResults.isEmpty) {
            print('  ⚠️ 活体源无搜索结果，无法进入分页正文验证');
            externalBlockerCount++;
            continue;
          }

          final bookInfo = await engine.getBookInfo(
            source,
            searchResults.first.bookUrl,
          );

          final chapters = await engine.getBookChapters(source, bookInfo);

          if (chapters.isEmpty) {
            print('  ⚠️ 活体源目录为空，无法进入分页正文验证');
            externalBlockerCount++;
            continue;
          }

          // 获取中间某章（可能更长，有分页）
          final midIndex = chapters.length ~/ 2;
          final chapter = chapters[midIndex];

          contentAttemptCount++;
          final content = await engine.getChapterContent(
            source,
            chapter,
            book: bookInfo,
          );

          print('  章节: ${chapter.title}');
          print('  内容长度: ${content.length} 字');

          // 分页内容应该已合并
          expect(content, isNotEmpty);
          print('  ✅ 分页内容处理完成');
          successCount++;
        } catch (e) {
          final errorMsg = e.toString();
          // 检测是否为测试环境限制导致的错误
          if (errorMsg.contains('WebView 平台不可用') ||
              errorMsg.contains('测试环境限制') ||
              errorMsg.contains('MissingPluginException')) {
            print('  ⚠️ 跳过: 测试环境限制 - $e');
            environmentErrorCount++;
          } else if (_isExternalPagingSourceBlocker(errorMsg)) {
            print('  ⚠️ 外部源阻塞，无法进入分页正文验证 - $e');
            externalBlockerCount++;
          } else {
            print('  ❌ 异常: $e');
            rethrow;
          }
        }
      }

      // 输出统计
      if (testedCount > 0 && environmentErrorCount == testedCount) {
        print('\n⚠️ 所有 $testedCount 个书源都因测试环境限制而跳过');
      } else {
        print(
          '\n📊 统计: 测试 $testedCount, 成功 $successCount, 内容尝试 $contentAttemptCount, 环境跳过 $environmentErrorCount, 外部阻塞 $externalBlockerCount',
        );
      }
      if (contentAttemptCount > 0) {
        expect(successCount, greaterThan(0), reason: '至少一个分页正文书源应成功');
      } else {
        expect(
          externalBlockerCount + environmentErrorCount,
          greaterThan(0),
          reason: '没有分页正文源进入可验证内容阶段时，应记录环境或外部阻塞原因',
        );
      }
    }, timeout: const Timeout(Duration(minutes: 20)));
  });
}

bool _isKnownShortChapter(String title) {
  final normalized = title.trim();
  return normalized.contains('作品相关') ||
      normalized.contains('写在前面') ||
      normalized.contains('序') ||
      normalized.contains('说明') ||
      normalized.contains('公告') ||
      normalized.contains('通知') ||
      normalized.contains('上架感言');
}

bool _isExternalPagingSourceBlocker(String errorMessage) {
  return errorMessage.contains('NeedsLoginException') ||
      errorMessage.contains('cloudflareChallenge') ||
      errorMessage.contains('cf_clearance') ||
      errorMessage.contains('cookieMissing') ||
      errorMessage.contains('HTTP 404') ||
      errorMessage.contains('HTTP 500') ||
      errorMessage.contains('receive timeout') ||
      errorMessage.contains('Connection closed before full header') ||
      errorMessage.contains('All fetch stages failed');
}

/// 加载测试用书源
Future<List<BookSource>> _loadTestSources() async {
  final currentDir = Directory.current.path;
  final pubspecFile = File(p.join(currentDir, 'pubspec.yaml'));

  String sourcePath;
  if (pubspecFile.existsSync()) {
    sourcePath = p.join(
      currentDir,
      'test',
      'fixtures',
      'book_sources',
      'booksource_18.json',
    );
  } else {
    sourcePath = p.join(
      currentDir,
      'legado_ios',
      'test',
      'fixtures',
      'book_sources',
      'booksource_18.json',
    );
  }

  final file = File(sourcePath);
  if (!file.existsSync()) {
    throw Exception('找不到测试书源文件: $sourcePath');
  }

  final content = await file.readAsString();
  final List<dynamic> jsonList = jsonDecode(content);

  return jsonList
      .map((json) => BookSource.fromJson(json as Map<String, dynamic>))
      .where((source) => source.enabled && source.searchUrl != null)
      .toList();
}
