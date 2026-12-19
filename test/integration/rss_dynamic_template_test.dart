import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';

void main() {
  group('RSS 动态模板集成测试', () {
    late RssTemplateEngine engine;

    setUp(() {
      engine = RssTemplateEngine();
      // 清理所有变量，确保测试隔离
      engine.clearAllVariables();
    });

    test('应该正确解析 example/rss_5.json 中的 {{page}} 模板', () {
      // 模拟 sortUrl 中的一个条目
      const template = '/yuedu/shuyuan/index.html?page={{page}}';
      const baseUrl = 'https://www.yckceo.com';
      const sourceUrl = 'https://www.yckceo.com';

      // 测试第1页
      final result1 = engine.resolveTemplate(
        template,
        baseUrl,
        sourceUrl,
        page: 1,
      );
      expect(result1, '/yuedu/shuyuan/index.html?page=1');

      // 测试第2页
      final result2 = engine.resolveTemplate(
        template,
        baseUrl,
        sourceUrl,
        page: 2,
      );
      expect(result2, '/yuedu/shuyuan/index.html?page=2');
    });

    test('应该正确解析 {{source.getVariable()}} 模板', () async {
      const template =
          '/yuedu/shuyuan/index.html?keys={{source.getVariable()}}&page={{page}}';
      const baseUrl = 'https://www.yckceo.com';
      const sourceUrl = 'https://www.yckceo.com';

      // 设置变量
      await engine.setVariable(sourceUrl, '测试关键词');

      // 解析模板
      final result = engine.resolveTemplate(
        template,
        baseUrl,
        sourceUrl,
        page: 1,
      );
      expect(result, '/yuedu/shuyuan/index.html?keys=测试关键词&page=1');
    });

    test('应该正确处理复杂的混合模板', () async {
      // 这个模板来自 rss_5.json 的实际配置
      const template =
          '/yuedu/shuyuan/index.html?keys={{source.getVariable()}}&uid=&order1=time&order2=1&ver=&faxian=&sousuo=&x18=<,&page={{page}}>';
      const baseUrl = 'https://www.yckceo.com';
      const sourceUrl = 'https://www.yckceo.com';

      // 设置变量
      await engine.setVariable(sourceUrl, '玄幻');

      // 解析模板
      final result = engine.resolveTemplate(
        template,
        baseUrl,
        sourceUrl,
        page: 3,
      );
      expect(
        result,
        '/yuedu/shuyuan/index.html?keys=玄幻&uid=&order1=time&order2=1&ver=&faxian=&sousuo=&x18=<,&page=3>',
      );
    });

    test('未设置变量时应该返回 null', () {
      const template = '/search?q={{source.getVariable()}}';
      const baseUrl = 'https://www.yckceo.com';
      const sourceUrl = 'https://www.yckceo.com';

      // 不设置变量
      final result = engine.resolveTemplate(template, baseUrl, sourceUrl);
      expect(result, isNull);
    });

    test('page 参数缺失且模板包含 {{page}} 时应返回 null', () {
      const template = '/page/{{page}}.html';
      const baseUrl = 'https://www.yckceo.com';
      const sourceUrl = 'https://www.yckceo.com';

      // 不传递 page 参数
      final result = engine.resolveTemplate(template, baseUrl, sourceUrl);
      expect(result, isNull);
    });

    test('应该保持向后兼容 - 静态 URL 不变', () {
      const template = '/yuedu/shuyuan/index.html';
      const baseUrl = 'https://www.yckceo.com';
      const sourceUrl = 'https://www.yckceo.com';

      final result = engine.resolveTemplate(template, baseUrl, sourceUrl);
      expect(result, '/yuedu/shuyuan/index.html');
    });
  });
}
