@Tags(['js'])
library;

// 中文万维书源测试用例
// 测试 ruleBookInfo.init 后的 tocUrl 模板变量替换问题

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  group('中文万维书源 - tocUrl 模板变量替换测试', () {
    late RuleAnalyzer ruleAnalyzer;

    setUp(() {
      ruleAnalyzer = RuleAnalyzer();
    });

    test('完整流程测试：模拟修复后的 _parseBookInfo 流程', () async {
      // 模拟真实 API 响应（来自 Playwright 测试获取）
      final apiResponse = jsonEncode({
        "code": "SUCCESS",
        "msg": "",
        "traceId": null,
        "data": {
          "otherBookList": [],
          "vtitle": "V章补贴声明",
          "bookVo": {
            "categoryColor": "#83c4ed",
            "bookChapterCount": 3208,
            "bookStatue": "03",
            "bookId": "320891",
            "wordCount": "1079.3万字",
            "bookImg": "https://images-pro.cread.com/update.jpg",
            "updateDate": "2018-12-08 11:03:52",
            "online": "23730",
            "categoryName": "请升级",
            "authorName": "请升级",
            "grade": "9.3",
            "introduction": "由于服务升级...",
            "bookName": "请升级",
            "popularity": "11647739",
          },
        },
      });

      // 书源规则
      const initRule = r'$.data.bookVo';
      const tocUrlRule =
          r'https://readbook-service-freebook.cread.com/cx/itf/getvolume?bookId={{$.bookId}}';
      const nameRule = r'$.bookName';
      const authorRule = r'$.authorName';

      // 1. 执行 init 规则
      final initResult = await ruleAnalyzer.analyze(initRule, apiResponse);
      expect(initResult, isA<Map>());

      // 2. 正确转换 init 结果（修复后的逻辑）
      String processedContent;
      if (initResult is Map || initResult is List) {
        processedContent = jsonEncode(initResult);
      } else {
        processedContent = initResult.toString();
      }

      // 3. 提取各字段
      final name = await ruleAnalyzer.analyze(nameRule, processedContent);
      final author = await ruleAnalyzer.analyze(authorRule, processedContent);
      final tocUrl = await ruleAnalyzer.analyze(tocUrlRule, processedContent);

      // 验证结果
      expect(name, equals('请升级'));
      expect(author, equals('请升级'));
      expect(
        tocUrl,
        equals(
          'https://readbook-service-freebook.cread.com/cx/itf/getvolume?bookId=320891',
        ),
      );
    });

    test('问题复现：init 规则返回 Map 后 toString() 无法被 JSONPath 解析', () async {
      // 模拟 API 响应
      final apiResponse = jsonEncode({
        "code": "SUCCESS",
        "msg": "",
        "data": {
          "bookVo": {
            "bookId": "320891",
            "bookName": "测试书籍",
            "authorName": "测试作者",
            "wordCount": "1079.3万字",
          },
        },
      });

      // 1. 执行 init 规则: $.data.bookVo
      final initResult = await ruleAnalyzer.analyze(
        r'$.data.bookVo',
        apiResponse,
      );

      // initResult 应该是一个 Map
      expect(initResult, isA<Map>());

      // 2. 模拟当前代码的问题：使用 toString()
      final processedContentBad = initResult.toString();

      // 3. 尝试在这个内容上解析 tocUrl 模板
      final tocUrlRule =
          r'https://readbook-service-freebook.cread.com/cx/itf/getvolume?bookId={{$.bookId}}';

      final tocUrlResultBad = await ruleAnalyzer.analyze(
        tocUrlRule,
        processedContentBad,
      );

      // 这里 bookId 会是空的，因为 toString() 产生的格式不是有效 JSON
      expect(
        tocUrlResultBad.toString().contains('bookId=320891'),
        isFalse,
        reason: 'toString() 产生的格式无法被 JSONPath 解析',
      );
    });

    test('正确做法：init 规则返回 Map 后使用 jsonEncode()', () async {
      // 模拟 API 响应
      final apiResponse = jsonEncode({
        "code": "SUCCESS",
        "msg": "",
        "data": {
          "bookVo": {
            "bookId": "320891",
            "bookName": "测试书籍",
            "authorName": "测试作者",
            "wordCount": "1079.3万字",
          },
        },
      });

      // 1. 执行 init 规则: $.data.bookVo
      final initResult = await ruleAnalyzer.analyze(
        r'$.data.bookVo',
        apiResponse,
      );

      // 2. 正确做法：当结果是 Map 或 List 时使用 jsonEncode()
      final processedContentGood = (initResult is Map || initResult is List)
          ? jsonEncode(initResult)
          : initResult.toString();

      // 3. 尝试在这个内容上解析 tocUrl 模板
      final tocUrlRule =
          r'https://readbook-service-freebook.cread.com/cx/itf/getvolume?bookId={{$.bookId}}';

      final tocUrlResultGood = await ruleAnalyzer.analyze(
        tocUrlRule,
        processedContentGood,
      );

      // 使用 jsonEncode() 后，bookId 应该能正确提取
      expect(
        tocUrlResultGood.toString().contains('bookId=320891'),
        isTrue,
        reason: 'jsonEncode() 产生有效 JSON，可以被 JSONPath 解析',
      );
    });

    test(r'简单字段提取：$.bookId 直接解析', () async {
      final bookVoJson = jsonEncode({"bookId": "320891", "bookName": "测试书籍"});

      final result = await ruleAnalyzer.analyze(r'$.bookId', bookVoJson);

      expect(result.toString(), equals('320891'));
    });

    test('模板变量替换测试', () async {
      final bookVoJson = jsonEncode({"bookId": "320891", "bookName": "测试书籍"});

      // 测试 {{$.bookId}} 模板替换
      final result = await ruleAnalyzer.analyze(
        r'https://example.com/api?id={{$.bookId}}',
        bookVoJson,
      );

      expect(result.toString(), equals('https://example.com/api?id=320891'));
    });
  });
}
