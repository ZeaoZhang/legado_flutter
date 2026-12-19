@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// 测试 @put:{key:value} 键值对格式
///
/// 这种格式允许在执行主规则的同时，执行副规则并存储结果到变量
/// 例如：$.comic_name@put:{bid:$.comic_id}
/// - 返回 comic_name
/// - 同时将 comic_id 存储到变量 bid
void main() {
  group('RuleAnalyzer @put:{key:value} 键值对格式测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test(r'单个键值对：$.comic_name@put:{bid:$.comic_id}', () async {
      // 模拟 kanman.com 的 JSON 响应
      const jsonData = '''
      {
        "data": [
          {
            "comic_id": "17745",
            "comic_name": "凤逆天下"
          }
        ]
      }
      ''';

      // 执行规则：提取 comic_name，同时将 comic_id 存储到变量 bid
      final result = await analyzer.analyze(
        r'$.data.[0].comic_name@put:{bid:$.data.[0].comic_id}',
        jsonData,
      );

      // 验证返回值：应该是 comic_name
      expect(result, '凤逆天下', reason: '应该返回主规则的结果');

      // 验证变量存储：bid 应该包含 comic_id
      final bidValue = await analyzer.analyze('@get:{bid}', '');
      expect(bidValue, '17745', reason: '应该能通过 @get:{bid} 获取存储的 comic_id');
    });

    test(r'多个键值对：$.name@put:{id:$.id,type:$.type}', () async {
      const jsonData = '''
      {
        "name": "测试书籍",
        "id": "12345",
        "type": "小说"
      }
      ''';

      // 执行规则：提取 name，同时存储 id 和 type
      final result = await analyzer.analyze(
        r'$.name@put:{id:$.id,type:$.type}',
        jsonData,
      );

      expect(result, '测试书籍', reason: '应该返回主规则的结果');

      // 验证两个变量都被存储
      final idValue = await analyzer.analyze('@get:{id}', '');
      final typeValue = await analyzer.analyze('@get:{type}', '');

      expect(idValue, '12345', reason: '应该能获取 id 变量');
      expect(typeValue, '小说', reason: '应该能获取 type 变量');
    });

    test('separate repeated keyvalue put markers store every value', () async {
      const jsonData = '{"name":"测试书籍","id":"12345","type":"小说"}';

      final result = await analyzer.analyze(
        r'$.name@put:{id:$.id}@put:{type:$.type}',
        jsonData,
      );
      final idValue = await analyzer.analyze('@get:{id}', '');
      final typeValue = await analyzer.analyze('@get:{type}', '');

      expect(result, '测试书籍');
      expect(idValue, '12345');
      expect(typeValue, '小说');
    });

    test('变量在后续规则中使用', () async {
      const searchJson = '''
      {
        "data": [
          {
            "comic_id": "17745",
            "comic_name": "凤逆天下"
          }
        ]
      }
      ''';

      // 步骤1：搜索阶段 - 存储 comic_id
      final searchResult = await analyzer.analyze(
        r'$.data.[0].comic_name@put:{bid:$.data.[0].comic_id}',
        searchJson,
      );

      expect(searchResult, '凤逆天下', reason: '应该返回漫画名');

      // 步骤2：使用 @get 获取存储的 comic_id
      final comicId = await analyzer.analyze('@get:{bid}', '');

      expect(comicId, '17745', reason: '应该能通过 @get:{bid} 获取之前存储的 comic_id');
    });

    test('键值对格式不影响简单格式', () async {
      const jsonData = '{"value": "test123"}';

      // 简单格式：将主规则结果存储到变量
      final result = await analyzer.analyze(r'$.value@put:{myvar}', jsonData);

      expect(result, 'test123', reason: '简单格式应该正常工作');

      final varValue = await analyzer.analyze('@get:{myvar}', '');
      expect(varValue, 'test123', reason: '简单格式的变量存储应该正常');
    });

    test('键值对中的规则可以是复杂表达式', () async {
      const jsonData = '''
      {
        "book": {
          "title": "书名",
          "meta": {
            "bookId": "98765"
          }
        }
      }
      ''';

      // 使用嵌套路径作为 value
      final result = await analyzer.analyze(
        r'$.book.title@put:{bookId:$.book.meta.bookId}',
        jsonData,
      );

      expect(result, '书名', reason: '应该返回主规则结果');

      final bookIdValue = await analyzer.analyze('@get:{bookId}', '');
      expect(bookIdValue, '98765', reason: '应该能提取嵌套路径的值');
    });

    test('空值不会覆盖已有变量', () async {
      // 先设置一个变量
      await analyzer.analyze(r'$.id@put:{myid}', '{"id": "original"}');

      final firstValue = await analyzer.analyze('@get:{myid}', '');
      expect(firstValue, 'original');

      // 尝试用空值设置
      await analyzer.analyze(
        r'$.name@put:{myid:$.nonexistent}',
        '{"name": "test"}',
      );

      // 变量应该保持原值（因为 $.nonexistent 返回 null）
      final secondValue = await analyzer.analyze('@get:{myid}', '');
      expect(secondValue, 'original', reason: 'null 值不应该覆盖已有变量');
    });
  });

  group('边界情况测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test('主规则为空时不应该崩溃', () async {
      const jsonData = '{"id": "123"}';

      // 只有 @put 部分，没有主规则
      // 注意：这种情况会被识别为 JSON 格式，返回 null
      final result = await analyzer.analyze(r'@put:{id:$.id}', jsonData);

      expect(result, null, reason: '纯 @put 规则应该返回 null');

      // 但变量应该被存储
      final idValue = await analyzer.analyze('@get:{id}', '');
      expect(idValue, '123');
    });

    test('@put 部分语法错误不影响主规则', () async {
      const jsonData = '{"name": "测试"}';

      // @put 部分有语法错误（无效的 JSONPath）
      final result = await analyzer.analyze(
        r'$.name@put:{bad:$invalid$path}',
        jsonData,
      );

      // 主规则应该正常返回
      expect(result, '测试', reason: '即使 @put 失败，主规则也应该执行');
    });

    test('包含特殊字符的变量名', () async {
      const jsonData = '{"value": "test", "id": "123"}';

      // 使用下划线和数字的变量名
      final result = await analyzer.analyze(
        r'$.value@put:{my_var_123:$.id}',
        jsonData,
      );

      expect(result, 'test');

      final varValue = await analyzer.analyze('@get:{my_var_123}', '');
      expect(varValue, '123');
    });
  });
}
