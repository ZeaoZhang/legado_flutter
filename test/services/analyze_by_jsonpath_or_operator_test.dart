import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_jsonpath.dart';

void main() {
  group('AnalyzeByJSONPath - JSONPath 的 || 运算符支持', () {
    // 使用接近真实接口返回结构的 JSON 数据进行测试
    const jsonStr = r'''
{
  "result": {
    "success": "success",
    "also": "also"
  },
  "data": {
    "empty": [],
    "items": [
      { "id": 1, "name": "Item 1" },
      { "id": 2, "name": "Item 2" }
    ]
  },
  "config": {
    "present": {
      "enabled": true,
      "threshold": 10
    }
  },
  "deep": {
    "level1": [
      { "level2": { "value": "v1" } },
      { "level2": { "value": "v2" } }
    ]
  }
}
''';

    late AnalyzeByJSONPath analyzer;

    setUp(() {
      analyzer = AnalyzeByJSONPath(jsonStr);
    });

    test(
      '1. getString 基础 OR：result.nonexistent||result.success 返回 success',
      () async {
        final result = await analyzer.getString(
          'result.nonexistent||result.success',
        );
        expect(result, equals('success'));
      },
    );

    test('2. getString 多个 OR：尝试 3 个路径，返回第一个存在的', () async {
      final result = await analyzer.getString(
        'result.missing1||result.missing2||result.also',
      );
      expect(result, equals('also'));
    });

    test('3. getList OR：data.empty||data.items 返回非空列表', () async {
      final result = await analyzer.getList('data.empty||data.items');
      expect(result, isNotNull);
      expect(result, isNotEmpty);
      expect(result!.length, equals(2));
      expect(result.first, isA<Map>());
    });

    test('4. getObject OR：config.missing||config.present 返回对象', () async {
      final result = await analyzer.getObject('config.missing||config.present');
      expect(result, isNotNull);
      expect(result, isA<Map>());
      expect((result as Map)['enabled'], isTrue);
      expect(result['threshold'], equals(10));
    });

    test('5. 所有路径都失败时返回 null', () async {
      final result = await analyzer.getString('result.a||result.b||result.c');
      expect(result, isNull);
    });

    test('6. 递归下降路径不存在时返回 null（不是字符串 "null"）', () async {
      final result = await analyzer.getString(r'$..not_exists_anywhere');
      expect(result, isNull);
    });
  });
}
