// @Tags(['network', 'integration'])
// library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';

void main() {
  group('纵横中文网 JSONPath 规则测试', () {
    test('排行榜 API - result.resultList 路径', () {
      const jsonStr = '''
{
  "code": 0,
  "message": "Success",
  "result": {
    "resultList": [
      {"bookName": "Test Book 1", "authorName": "Author 1"},
      {"bookName": "Test Book 2", "authorName": "Author 2"}
    ],
    "title": "24小时畅销榜"
  }
}
''';

      // 测试 result.resultList 路径
      final result1 = EnhancedJsonPathParser.executeJsonPath(
        'result.resultList',
        jsonStr,
      );

      expect(result1, isA<List>());
      expect((result1 as List).length, 2);
    });

    test('分类 API - result.bookList 路径', () {
      const jsonStr = '''
{
  "code": 0,
  "message": "Success",
  "result": {
    "bookList": [
      {"bookName": "Book A", "authorName": "Author A"},
      {"bookName": "Book B", "authorName": "Author B"}
    ],
    "pageNum": 1
  }
}
''';

      // 测试 result.bookList 路径
      final result2 = EnhancedJsonPathParser.executeJsonPath(
        'result.bookList',
        jsonStr,
      );

      expect(result2, isA<List>());
      expect((result2 as List).length, 2);
    });

    test('搜索 API - 错误的规则路径', () {
      // 这是搜索 API 返回的数据结构
      const jsonStr = '''
{
  "code": 0,
  "data": {
    "recDataList": [
      {"bookName": "Search Result 1"},
      {"bookName": "Search Result 2"}
    ]
  },
  "message": "成功"
}
''';

      // 使用发现规则解析搜索结果 - 应该失败
      final result3 = EnhancedJsonPathParser.executeJsonPath(
        'result.resultList',
        jsonStr,
      );

      final result4 = EnhancedJsonPathParser.executeJsonPath(
        'result.bookList',
        jsonStr,
      );

      // 两个都应该是 null，因为搜索数据没有 result 字段
      expect(result3, isNull);
      expect(result4, isNull);
    });
  });
}
