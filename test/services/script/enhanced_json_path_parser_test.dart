import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/rule_parsers.dart';

void main() {
  group('EnhancedJsonPathParser - HTML清理功能测试', () {
    test('正常JSON应该能正常解析', () {
      // Arrange
      const jsonContent =
          '{"data": {"name": "Test Book", "author": "Test Author"}}';
      const rule = '\$.data.name';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(rule, jsonContent);

      // Assert
      expect(result, 'Test Book');
    });

    test('HTML包裹的JSON（有body标签）应该成功提取并解析', () {
      // Arrange
      const htmlWrappedJson =
          '<html><head></head><body>{"data":{"tab_title":"更新","update":[{"comicUpdateDate":"2024-01-01","info":[{"name":"Book 1"}]}]}}</body></html>';
      const rule = '\$.data.tab_title';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(
        rule,
        htmlWrappedJson,
      );

      // Assert
      expect(result, '更新');
    });

    test('HTML包裹的JSON（有body标签带属性）应该成功提取并解析', () {
      // Arrange
      const htmlWrappedJson =
          '<html><head></head><body class="content">{"data":{"name":"Test"}}</body></html>';
      const rule = '\$.data.name';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(
        rule,
        htmlWrappedJson,
      );

      // Assert
      expect(result, 'Test');
    });

    test('HTML包裹的JSON（无body标签）应该移除HTML标签并解析', () {
      // Arrange
      const htmlWrappedJson =
          '<html><head><title>Test</title></head>{"data":{"name":"Test Book"}}</html>';
      const rule = '\$.data.name';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(
        rule,
        htmlWrappedJson,
      );

      // Assert
      expect(result, 'Test Book');
    });

    test('DOCTYPE声明的HTML包裹JSON应该能正常处理', () {
      // Arrange
      const htmlWrappedJson =
          '<!DOCTYPE html><html><head></head><body>{"data":{"value":"123"}}</body></html>';
      const rule = '\$.data.value';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(
        rule,
        htmlWrappedJson,
      );

      // Assert
      expect(result, '123');
    });

    test('复杂JSONPath - 数组提取', () {
      // Arrange
      const htmlWrappedJson =
          '<html><head></head><body>{"data":{"update":[{"info":[{"name":"Book 1"}]},{"info":[{"name":"Book 2"}]}]}}</body></html>';
      const rule = '\$.data.update[*].info[*]';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(
        rule,
        htmlWrappedJson,
      );

      // Assert
      expect(result, isA<List>());
      expect((result as List).length, greaterThan(0));
    });

    test('非HTML内容但以尖括号开头应该原样处理', () {
      // Arrange
      const content = '<xml>not a valid json</xml>';
      const rule = '\$.data';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(rule, content);

      // Assert
      // 应该返回null，因为不是有效的JSON
      expect(result, isNull);
    });

    test('错误的JSON应该返回null', () {
      // Arrange
      const invalidJson = 'this is not json';
      const rule = '\$.data';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(rule, invalidJson);

      // Assert
      expect(result, isNull);
    });

    test('空字符串应该返回null', () {
      // Arrange
      const emptyContent = '';
      const rule = '\$.data';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(rule, emptyContent);

      // Assert
      expect(result, isNull);
    });

    test('只有空格的内容应该返回null', () {
      // Arrange
      const whitespaceContent = '   \n\t   ';
      const rule = '\$.data';

      // Act
      final result = EnhancedJsonPathParser.executeJsonPath(
        rule,
        whitespaceContent,
      );

      // Assert
      expect(result, isNull);
    });
  });

  group('EnhancedJsonPathParser - JSONPath功能测试', () {
    test('简单字段选择', () {
      const json = '{"name": "Book Title", "author": "Author Name"}';
      final result = EnhancedJsonPathParser.executeJsonPath('\$.name', json);
      expect(result, 'Book Title');
    });

    test('嵌套字段选择', () {
      const json = '{"data": {"book": {"title": "Test Book"}}}';
      final result = EnhancedJsonPathParser.executeJsonPath(
        '\$.data.book.title',
        json,
      );
      expect(result, 'Test Book');
    });

    test('数组索引选择', () {
      const json = '{"books": [{"name": "Book 1"}, {"name": "Book 2"}]}';
      final result = EnhancedJsonPathParser.executeJsonPath(
        '\$.books[0].name',
        json,
      );
      expect(result, 'Book 1');
    });

    test('通配符选择', () {
      const json = '{"books": [{"name": "Book 1"}, {"name": "Book 2"}]}';
      final result = EnhancedJsonPathParser.executeJsonPath(
        '\$.books[*].name',
        json,
      );
      expect(result, isA<List>());
      expect((result as List).length, 2);
      expect(result, contains('Book 1'));
      expect(result, contains('Book 2'));
    });

    test('递归下降选择（\$..）', () {
      const json =
          '{"success":true,"info":{"episodes":{"episode":[{"id":1758159,"name":"雨中月与守护光","sound_id":12101536}],"music":[]}}}';

      final result = EnhancedJsonPathParser.executeJsonPath(
        r'$..info.episodes.episode[*]',
        json,
      );

      expect(result, isA<List>());
      expect((result as List).length, 1);
      expect(result.first, isA<Map>());
      expect((result.first as Map)['sound_id'], 12101536);
    });
  });
}
