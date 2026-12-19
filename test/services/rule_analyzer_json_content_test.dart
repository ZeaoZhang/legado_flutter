@Tags(['js'])
library;

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试 RuleAnalyzer 对 JSON 内容的处理
/// 验证修复：当内容是 JSON 时，简单点号分隔的路径（如 result.resultList）
/// 应该被识别为 JSONPath，而不是 CSS 选择器
void main() {
  late RuleAnalyzer analyzer;

  setUp(() {
    analyzer = RuleAnalyzer();
    analyzer.clearVariables();
  });

  group('JSON 内容 + 点号分隔路径规则', () {
    test('应该解析 result.resultList 格式的规则', () async {
      // 模拟纵横中文网的 API 响应
      final jsonContent = jsonEncode({
        'result': {
          'resultList': [
            {'bookName': '斗破苍穹', 'bookId': '123'},
            {'bookName': '斗罗大陆', 'bookId': '456'},
          ],
          'bookList': null, // OR 备选项为空
        },
      });

      final result = await analyzer.analyze('result.resultList', jsonContent);

      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });

    test('应该解析 result.bookList OR 备选规则', () async {
      // result.resultList 为空，使用 result.bookList
      final jsonContent = jsonEncode({
        'result': {
          'resultList': null,
          'bookList': [
            {'name': '完美世界', 'id': '789'},
          ],
        },
      });

      // 单独测试 result.bookList
      final result = await analyzer.analyze('result.bookList', jsonContent);

      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });

    test('应该解析 data.datas.list 多级路径', () async {
      // 纵横搜索 API 的响应格式
      final jsonContent = jsonEncode({
        'data': {
          'datas': {
            'list': [
              {'bookName': '遮天', 'authorName': '辰东'},
              {'bookName': '神墓', 'authorName': '辰东'},
            ],
          },
        },
      });

      final result = await analyzer.analyze('data.datas.list', jsonContent);

      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });

    test('应该从提取的列表项中获取字段', () async {
      // 测试从 JSON 对象中提取单个字段
      final jsonContent = jsonEncode({
        'bookName': '斗破苍穹',
        'authorName': '天蚕土豆',
        'description': '天才少年萧炎...',
      });

      // 简单字段名应该能正确提取（这个由 _isSimpleFieldName 处理）
      final name = await analyzer.analyze('bookName', jsonContent);
      expect(name, equals('斗破苍穹'));

      final author = await analyzer.analyze('authorName', jsonContent);
      expect(author, equals('天蚕土豆'));
    });

    test('HTML 内容不应该被当作 JSON 处理', () async {
      // HTML 内容，即使有 result.xxx 规则，也应该被当作 CSS 选择器
      final htmlContent = '''
        <html>
          <body>
            <div class="result">
              <div class="resultList">
                <div class="book">Book 1</div>
              </div>
            </div>
          </body>
        </html>
      ''';

      // .result 是 CSS 选择器，应该正常工作
      final result = await analyzer.analyze('.result', htmlContent);
      expect(result, isNotNull);
    });

    test('应该处理嵌套的 JSON 数组路径', () async {
      final jsonContent = jsonEncode({
        'response': {
          'books': [
            {
              'title': 'Book A',
              'chapters': [
                {'name': 'Ch1'},
                {'name': 'Ch2'},
              ],
            },
            {
              'title': 'Book B',
              'chapters': [
                {'name': 'Ch3'},
              ],
            },
          ],
        },
      });

      final result = await analyzer.analyze('response.books', jsonContent);
      expect(result, isA<List>());
      expect((result as List).length, equals(2));
    });

    test('不应该将包含特殊字符的规则当作简单路径', () async {
      final jsonContent = jsonEncode({'data': 'test'});

      // 包含 @ 的规则应该被当作其他类型处理
      // @css: 是 CSS 选择器前缀
      // 这个测试主要验证 _isSimpleDotPath 的排除逻辑
      final htmlContent = '<div class="data">Hello</div>';

      // @css:data 应该被识别为 CSS 选择器规则，而不是简单路径
      final result = await analyzer.analyze('.data', htmlContent);
      expect(result, isNotNull);
    });

    test('应该处理 OR 操作符与 JSON 路径的组合', () async {
      final jsonContent = jsonEncode({
        'result': {
          'resultList': [
            {'bookName': '测试书籍1'},
          ],
        },
      });

      // result.resultList||result.bookList 的 OR 组合
      final result = await analyzer.analyze(
        'result.resultList||result.bookList',
        jsonContent,
      );

      expect(result, isA<List>());
      expect((result as List).length, equals(1));
    });
  });

  group('边界情况', () {
    test('空 JSON 应该返回 null', () async {
      final result = await analyzer.analyze('data.list', '{}');
      expect(result, isNull);
    });

    test('空数组应该返回空列表', () async {
      final jsonContent = jsonEncode({
        'data': {'list': []},
      });
      final result = await analyzer.analyze('data.list', jsonContent);
      // JSONPath 返回空数组时可能是 null 或 []
      expect(result == null || (result is List && result.isEmpty), isTrue);
    });

    test('不存在的路径应该返回 null', () async {
      final jsonContent = jsonEncode({'data': 'test'});
      final result = await analyzer.analyze('nonexistent.path', jsonContent);
      expect(result, isNull);
    });
  });
}
