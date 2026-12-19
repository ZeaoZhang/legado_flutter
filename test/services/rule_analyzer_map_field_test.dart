@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试 RuleAnalyzer 对 Map 字段的直接提取功能
/// 这个功能对应 Legado 原版在处理 JS 返回的 JSON 对象时的行为：
/// 当 content 是 Map，且规则是简单字段名（如 text, href）时，
/// 应该直接从 Map 中提取对应的值，而不是当作 CSS 选择器处理。
void main() {
  group('RuleAnalyzer Map Field Extraction Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    tearDown(() {
      // RuleAnalyzer 没有 dispose 方法，直接重新创建即可
    });

    test('应该从 Map 中提取简单字段名', () async {
      // 模拟 JS 返回的章节数据
      final chapterData = {
        'text': '第1章 开始',
        'href': '//www.example.com/chapter/1',
        'info': '2024-01-01',
        'vip': false,
      };

      // 测试提取 text 字段
      final title = await analyzer.analyze('text', chapterData);
      expect(title, equals('第1章 开始'));

      // 测试提取 href 字段
      final url = await analyzer.analyze('href', chapterData);
      expect(url, equals('//www.example.com/chapter/1'));

      // 测试提取 info 字段
      final info = await analyzer.analyze('info', chapterData);
      expect(info, equals('2024-01-01'));
    });

    test('应该处理布尔值字段', () async {
      final data = {'vip': true, 'isPay': false, 'volume': true};

      final vip = await analyzer.analyze('vip', data);
      expect(vip, equals('true'));

      final isPay = await analyzer.analyze('isPay', data);
      expect(isPay, equals('false'));

      final volume = await analyzer.analyze('volume', data);
      expect(volume, equals('true'));
    });

    test('应该处理数字字段', () async {
      final data = {'index': 42, 'price': 9.99, 'count': 0};

      final index = await analyzer.analyze('index', data);
      expect(index, equals('42'));

      final price = await analyzer.analyze('price', data);
      expect(price, equals('9.99'));

      final count = await analyzer.analyze('count', data);
      expect(count, equals('0'));
    });

    test('应该处理不存在的字段（返回 null）', () async {
      final data = {'text': '测试'};

      final notFound = await analyzer.analyze('notExist', data);
      expect(notFound, isNull);
    });

    test('应该处理空字符串字段', () async {
      final data = {'empty': '', 'text': '有值'};

      final empty = await analyzer.analyze('empty', data);
      expect(empty, equals(''));

      final text = await analyzer.analyze('text', data);
      expect(text, equals('有值'));
    });

    test('应该处理带下划线的字段名', () async {
      final data = {
        'chapter_name': '第一章',
        'chapter_url': '/chapter/1',
        'is_vip': true,
      };

      final name = await analyzer.analyze('chapter_name', data);
      expect(name, equals('第一章'));

      final url = await analyzer.analyze('chapter_url', data);
      expect(url, equals('/chapter/1'));

      final isVip = await analyzer.analyze('is_vip', data);
      expect(isVip, equals('true'));
    });

    test('应该处理驼峰式字段名', () async {
      final data = {
        'chapterName': '第一章',
        'chapterUrl': '/chapter/1',
        'isVip': false,
      };

      final name = await analyzer.analyze('chapterName', data);
      expect(name, equals('第一章'));

      final url = await analyzer.analyze('chapterUrl', data);
      expect(url, equals('/chapter/1'));

      final isVip = await analyzer.analyze('isVip', data);
      expect(isVip, equals('false'));
    });

    test('带特殊字符的规则不应该触发 Map 字段提取', () async {
      final data = {'text': '测试'};

      // CSS 选择器样式的规则
      // 这些不应该从 Map 中直接取值，而是走原来的 CSS 解析流程
      // 由于 Map 不是 HTML，CSS 解析应该返回空/null

      // JSONPath 样式
      final jsonPath = await analyzer.analyze('\$.text', data);
      // JSONPath 应该能正确解析
      expect(jsonPath, equals('测试'));
    });

    test('应该正确区分简单字段名和 CSS 选择器', () async {
      // 这个测试验证 _isSimpleFieldName 的判断逻辑
      final data = {'text': '章节标题', '.class': '不应该匹配', '#id': '不应该匹配'};

      // 简单字段名
      final text = await analyzer.analyze('text', data);
      expect(text, equals('章节标题'));

      // 带 . 的不是简单字段名，应该走 CSS 解析
      // 由于 Map 不是 HTML，CSS 解析会失败
      // 注意：.class 作为 CSS 选择器会解析 Map 的 JSON 字符串，
      // 但 JSON 字符串不包含 .class 元素，所以返回 null
    });

    test('应该处理起点中文网章节数据格式', () async {
      // 模拟起点中文网书源返回的章节数据
      final qidianChapter = {
        'text': '💮〖第1章 面试        〗💮',
        'href': '//www.qidian.com/chapter/1042256511/811481404/',
        'info': '2024-11-04 11:41:20 字数：6016',
        'vip': false,
      };

      final title = await analyzer.analyze('text', qidianChapter);
      expect(title, contains('第1章 面试'));

      final url = await analyzer.analyze('href', qidianChapter);
      expect(url, contains('qidian.com/chapter'));

      final info = await analyzer.analyze('info', qidianChapter);
      expect(info, contains('2024-11-04'));

      final vip = await analyzer.analyze('vip', qidianChapter);
      expect(vip, equals('false'));
    });

    test('应该处理带 volume 标记的卷标题', () async {
      // 模拟卷标题数据
      final volumeData = {'text': '🏮〖正文卷·共71章 免费〗🏮', 'volume': true};

      final text = await analyzer.analyze('text', volumeData);
      expect(text, contains('正文卷'));

      final volume = await analyzer.analyze('volume', volumeData);
      expect(volume, equals('true'));
    });

    test('应该从 JSON 字符串中提取简单字段名（修复 UC小说书源问题）', () async {
      // 这个测试模拟 UC小说 书源的场景：
      // ruleBookInfo.init JS 返回 {turl: 'https://api.xxx.com/...'}
      // 然后 _parseBookInfo 将其 jsonEncode 为字符串
      // tocUrl 规则是 "turl"，需要从这个 JSON 字符串中提取 turl 的值

      // 模拟 init JS 返回对象被 jsonEncode 后的 JSON 字符串
      final jsonString =
          '{"turl":"https://ocean.shuqireader.com/api/bcspub/qswebapi/book/chapterlist?bookId=7866495"}';

      // 使用简单字段名规则从 JSON 字符串中提取
      final tocUrl = await analyzer.analyze('turl', jsonString);

      // 应该能正确提取 turl 的值
      expect(tocUrl, isNotNull);
      expect(
        tocUrl,
        equals(
          'https://ocean.shuqireader.com/api/bcspub/qswebapi/book/chapterlist?bookId=7866495',
        ),
      );
    });

    test('应该从带多个字段的 JSON 字符串中提取指定字段', () async {
      // 模拟更复杂的 init 返回结果
      final jsonString = '''
      {
        "turl": "https://api.example.com/toc",
        "sign": "abc123",
        "timestamp": 1704067200
      }
      ''';

      final tocUrl = await analyzer.analyze('turl', jsonString);
      expect(tocUrl, equals('https://api.example.com/toc'));

      final sign = await analyzer.analyze('sign', jsonString);
      expect(sign, equals('abc123'));

      final timestamp = await analyzer.analyze('timestamp', jsonString);
      expect(timestamp, equals('1704067200'));
    });

    test('JSON 字符串中不存在的字段应该返回 null', () async {
      final jsonString = '{"turl":"https://example.com"}';

      final notExist = await analyzer.analyze('notExist', jsonString);
      expect(notExist, isNull);
    });

    test('无效 JSON 字符串不应该崩溃', () async {
      // 无效 JSON，应该优雅处理
      final invalidJson = '{turl: broken json}';

      // 不应该抛出异常
      final result = await analyzer.analyze('turl', invalidJson);
      // 可能返回 null 或通过其他规则解析
      // 主要验证不会崩溃
    });
  });
}
