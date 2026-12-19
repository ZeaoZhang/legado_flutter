import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('RssTemplateEngine', () {
    late RssTemplateEngine engine;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      engine = RssTemplateEngine();
      // 清理所有变量，确保测试隔离
      await engine.clearAllVariables();
    });

    test('初始化成功', () {
      expect(engine, isNotNull);
    });

    group('变量管理', () {
      test('setVariable 和 getVariable', () async {
        await engine.setVariable('http://example.com', 'test-value');
        expect(engine.getVariable('http://example.com'), 'test-value');
      });

      test('未设置变量时返回 null', () {
        expect(engine.getVariable('http://example.com'), isNull);
      });

      test('clearVariable 清除变量', () async {
        await engine.setVariable('http://example.com', 'test-value');
        await engine.clearVariable('http://example.com');
        expect(engine.getVariable('http://example.com'), isNull);
      });

      test('不同源的变量相互独立', () async {
        await engine.setVariable('http://example1.com', 'value1');
        await engine.setVariable('http://example2.com', 'value2');
        expect(engine.getVariable('http://example1.com'), 'value1');
        expect(engine.getVariable('http://example2.com'), 'value2');
      });

      test('clearAllVariables 清除所有变量', () async {
        await engine.setVariable('http://example1.com', 'value1');
        await engine.setVariable('http://example2.com', 'value2');
        await engine.clearAllVariables();
        expect(engine.getVariable('http://example1.com'), isNull);
        expect(engine.getVariable('http://example2.com'), isNull);
      });
    });

    group('改址变量迁移', () {
      test('旧变量迁移到新地址并清理旧键', () async {
        await engine.setVariable('http://old.example', '旧值');
        expect(
          await engine.migrateVariable(
            'http://old.example',
            'http://new.example',
          ),
          RssVariableMigration.migrated,
        );
        expect(engine.getVariable('http://new.example'), '旧值');
        expect(engine.getVariable('http://old.example'), isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(
            'rss_source_variable_${Uri.encodeComponent('http://new.example')}',
          ),
          '旧值',
        );
      });

      test('空串是有效变量值并同样迁移', () async {
        await engine.setVariable('http://old.example', '');
        expect(engine.hasVariable('http://old.example'), isTrue);
        expect(
          await engine.migrateVariable(
            'http://old.example',
            'http://new.example',
          ),
          RssVariableMigration.migrated,
        );
        expect(engine.hasVariable('http://new.example'), isTrue);
        expect(engine.getVariable('http://new.example'), '');
        expect(engine.hasVariable('http://old.example'), isFalse);
      });

      test('新地址已有变量时不覆盖且保留旧值', () async {
        await engine.setVariable('http://old.example', '旧值');
        await engine.setVariable('http://new.example', '已有值');
        expect(
          await engine.migrateVariable(
            'http://old.example',
            'http://new.example',
          ),
          RssVariableMigration.conflict,
        );
        expect(engine.getVariable('http://old.example'), '旧值');
        expect(engine.getVariable('http://new.example'), '已有值');
      });

      test('预写后可中止，保留旧键并清理新键', () async {
        await engine.setVariable('http://old.example', '旧值');
        expect(
          await engine.prepareVariableMigration(
            'http://old.example',
            'http://new.example',
          ),
          RssVariableMigration.migrated,
        );
        expect(engine.getVariable('http://old.example'), '旧值');
        await engine.abortVariableMigration(
          'http://old.example',
          'http://new.example',
        );
        expect(engine.getVariable('http://old.example'), '旧值');
        expect(engine.getVariable('http://new.example'), isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString(
            'rss_source_variable_${Uri.encodeComponent('http://old.example')}',
          ),
          '旧值',
        );
        expect(
          prefs.getString(
            'rss_source_variable_${Uri.encodeComponent('http://new.example')}',
          ),
          isNull,
        );
      });

      test('无旧变量或同地址不改动现有配置', () async {
        expect(
          await engine.migrateVariable(
            'http://missing.example',
            'http://new.example',
          ),
          RssVariableMigration.none,
        );
        expect(engine.getVariable('http://new.example'), isNull);
        await engine.setVariable('http://same.example', '值');
        expect(
          await engine.migrateVariable(
            'http://same.example',
            'http://same.example',
          ),
          RssVariableMigration.none,
        );
        expect(engine.getVariable('http://same.example'), '值');
      });
    });

    group('模板解析', () {
      test('{{page}} 模板解析 - 单个变量', () {
        final result = engine.resolveTemplate(
          '/page/{{page}}.html',
          'https://example.com',
          'https://example.com',
          page: 2,
        );
        expect(result, '/page/2.html');
      });

      test('{{page}} 模板解析 - 多个相同变量', () {
        final result = engine.resolveTemplate(
          '/api?p1={{page}}&p2={{page}}',
          'https://example.com',
          'https://example.com',
          page: 5,
        );
        expect(result, '/api?p1=5&p2=5');
      });

      test('{{page}} 模板解析 - page 参数缺失返回 null', () {
        final result = engine.resolveTemplate(
          '/page/{{page}}.html',
          'https://example.com',
          'https://example.com',
        );
        expect(result, isNull);
      });

      test('{{source.getVariable()}} 模板解析 - 已设置变量', () async {
        await engine.setVariable('http://example.com', 'keyword123');

        final result = engine.resolveTemplate(
          '/search?q={{source.getVariable()}}',
          'https://example.com',
          'http://example.com',
        );
        expect(result, '/search?q=keyword123');
      });

      test('{{source.getVariable()}} 模板解析 - 未设置变量返回 null', () {
        final result = engine.resolveTemplate(
          '/search?q={{source.getVariable()}}',
          'https://example.com',
          'http://example.com',
        );
        expect(result, isNull);
      });

      test('{{baseUrl}} 模板解析', () {
        final result = engine.resolveTemplate(
          '{{baseUrl}}/api/list',
          'https://example.com/base',
          'https://example.com',
        );
        expect(result, 'https://example.com/base/api/list');
      });

      test('{{bhost()}} 模板解析 - 有端口', () {
        final result = engine.resolveTemplate(
          '{{bhost()}}/api',
          'https://example.com:8080/base',
          'https://example.com',
        );
        expect(result, 'https://example.com:8080/api');
      });

      test('{{bhost()}} 模板解析 - 无端口', () {
        final result = engine.resolveTemplate(
          '{{bhost()}}/api',
          'https://example.com/base',
          'https://example.com',
        );
        expect(result, 'https://example.com/api');
      });

      test('混合表达式解析 - 按优先级替换', () async {
        await engine.setVariable('http://example.com', 'test');

        final result = engine.resolveTemplate(
          '{{bhost()}}/api/{{source.getVariable()}}?page={{page}}',
          'https://example.com:8080/base',
          'http://example.com',
          page: 3,
        );
        expect(result, 'https://example.com:8080/api/test?page=3');
      });

      test('混合表达式解析 - baseUrl 优先级最高', () {
        final result = engine.resolveTemplate(
          '{{baseUrl}}/search?page={{page}}',
          'https://example.com/base',
          'https://example.com',
          page: 1,
        );
        expect(result, 'https://example.com/base/search?page=1');
      });

      test('未识别的表达式返回 null', () {
        final result = engine.resolveTemplate(
          '/api/{{unknownExpression}}',
          'https://example.com',
          'https://example.com',
        );
        expect(result, isNull);
      });

      test('静态 URL 不变', () {
        final result = engine.resolveTemplate(
          '/api/list',
          'https://example.com',
          'https://example.com',
        );
        expect(result, '/api/list');
      });
    });
  });
}
