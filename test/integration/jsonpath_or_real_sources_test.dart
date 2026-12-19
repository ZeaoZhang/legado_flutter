import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_jsonpath.dart';

/// 集成测试：验证 JSONPath || 运算符在真实书源场景中的工作
///
/// 这些规则来自 example/booksource_18.json 和 booksource_249.json
void main() {
  group('JSONPath || 运算符 - 真实书源规则', () {
    test('规则: result.resultList||result.bookList', () async {
      // 模拟 API 返回的 JSON，只有 result.bookList 存在
      final json = {
        'result': {
          'bookList': [
            {'name': '测试书籍1', 'author': '作者1'},
            {'name': '测试书籍2', 'author': '作者2'},
          ],
          'total': 2,
        },
      };

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getList(
        'result.resultList||result.bookList',
      );

      // 应该回退到第二个规则并成功获取列表
      expect(result, isNotNull);
      expect(result, hasLength(2));
    });

    test('规则: \$.cateFineName||\$.categoryName', () async {
      final json = {'categoryName': '玄幻', 'bookCount': 100};

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getString(
        '\$.cateFineName||\$.categoryName',
      );

      expect(result, equals('玄幻'));
    });

    test('规则: \$.latestChapterName||\$.theNewChapter', () async {
      final json = {'theNewChapter': '第一百章 大结局', 'updateTime': '2025-12-15'};

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getString(
        '\$.latestChapterName||\$.theNewChapter',
      );

      expect(result, equals('第一百章 大结局'));
    });

    test('规则: \$.author||\$.copyright', () async {
      final json = {'copyright': '版权作者', 'bookId': 12345};

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getString('\$.author||\$.copyright');

      expect(result, equals('版权作者'));
    });

    test('规则: \$.book_id||\$.bookId||\$.series_id (三重 OR)', () async {
      final json = {'series_id': '98765', 'title': '测试书籍'};

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getString(
        '\$.book_id||\$.bookId||\$.series_id',
      );

      expect(result, equals('98765'));
    });

    test('规则: \$.data.searchList||\$.data.bookList', () async {
      final json = {
        'data': {
          'bookList': [
            {'id': 1, 'title': '书1'},
            {'id': 2, 'title': '书2'},
          ],
        },
      };

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getList(
        '\$.data.searchList||\$.data.bookList',
      );

      expect(result, isNotNull);
      expect(result, hasLength(2));
    });

    test('所有 OR 规则都失败时返回 null', () async {
      final json = {'someOtherField': 'value'};

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getString(
        '\$.nonexistent1||\$.nonexistent2||\$.nonexistent3',
      );

      expect(result, isNull);
    });

    test('复杂嵌套路径的 OR 规则', () async {
      final json = {
        'data': {
          'novel_list': [
            {'name': '小说1'},
            {'name': '小说2'},
          ],
        },
      };

      final analyzer = AnalyzeByJSONPath(jsonEncode(json));
      final result = await analyzer.getList(
        '\$.data.book_array||\$.data.novel_list',
      );

      expect(result, isNotNull);
      expect(result, hasLength(2));
    });
  });
}
