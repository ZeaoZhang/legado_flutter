import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/utils/rss_source_rule_validator.dart';

void main() {
  group('RssSourceRuleValidator', () {
    RssSource buildBaseSource() {
      return RssSource(
        sourceUrl: 'https://example.com/feed',
        sourceName: '测试RSS源',
      );
    }

    group('必填字段校验', () {
      test('sourceUrl 为空时返回错误', () {
        final source = RssSource(sourceUrl: '', sourceName: '测试RSS源');

        final result = RssSourceRuleValidator.validate(source);

        expect(result.isValid, false);
        expect(result.errors.any((e) => e.contains('sourceUrl')), true);
      });

      test('sourceName 为空时返回错误', () {
        final source = RssSource(
          sourceUrl: 'https://example.com/feed',
          sourceName: '',
        );

        final result = RssSourceRuleValidator.validate(source);

        expect(result.isValid, false);
        expect(result.errors.any((e) => e.contains('sourceName')), true);
      });

      test('必填字段都有值时通过校验', () {
        final source = buildBaseSource();

        final result = RssSourceRuleValidator.validate(source);

        expect(result.isValid, true);
        expect(result.errors, isEmpty);
      });
    });

    group('模板语法校验', () {
      test('合法规则不返回错误', () {
        final source = buildBaseSource().copyWith(
          ruleArticles: '@css:.article',
          ruleTitle: '{{@css:.title}}',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test('不支持的 \${} 模板会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: r'${title}');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('包含不支持的 \${} 模板')), true);
      });

      test('{{}} 模板不成对会报错', () {
        final source = buildBaseSource().copyWith(ruleContent: '{{content');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('{{}} 模板不成对')), true);
      });

      test('JS 规则跳过模板校验', () {
        final source = buildBaseSource().copyWith(
          injectJs: '@js: return "{{";',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('JavaScript 规则校验', () {
      test('<js> 和 </js> 不成对会报错', () {
        final source = buildBaseSource().copyWith(
          ruleTitle: '<js>return "test"',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('<js> 和 </js> 标签不成对')), true);
      });

      test('@js: 后缺少代码会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '@js:');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@js: 后缺少 JavaScript 代码')), true);
      });

      test('合法的 JS 规则不报错', () {
        final source = buildBaseSource().copyWith(
          ruleTitle: '@js: return result.title',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test('合法的 <js>...</js> 规则不报错', () {
        final source = buildBaseSource().copyWith(
          ruleTitle: '<js>return result.title</js>',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('规则前缀校验', () {
      test('@css: 后缺少选择器会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '@css:');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@css: 后缺少 CSS 选择器')), true);
      });

      test('@xpath: 后缺少表达式会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '@xpath:');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@xpath: 后缺少 XPath 表达式')), true);
      });

      test('@json: 后缺少表达式会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '@json:');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@json: 后缺少 JSONPath 表达式')), true);
      });

      test('@get:{} 中缺少变量名会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '@get:{}');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@get:{} 中缺少变量名')), true);
      });

      test('合法的规则前缀不报错', () {
        final source = buildBaseSource().copyWith(
          ruleArticles: '@css:.article-list',
          ruleTitle: '@xpath://div[@class="title"]/text()',
          ruleDescription: r'@json:$.description',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('正则替换语法校验', () {
      test('## 后的正则表达式语法错误会报错', () {
        final source = buildBaseSource().copyWith(
          ruleContent: '.content@html##[invalid regex',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('## 后的正则表达式语法错误')), true);
      });

      test('合法的 ## 正则替换不报错', () {
        final source = buildBaseSource().copyWith(
          ruleContent: '.content@html##<br>##\\n',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('操作符校验', () {
      test('@@ 操作符前后为空会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '@@.title');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@@ 操作符前后不能为空')), true);
      });

      test('&& 操作符前后为空会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '.title&&');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('&& 操作符前后不能为空')), true);
      });

      test('|| 操作符前后为空会报错', () {
        final source = buildBaseSource().copyWith(ruleTitle: '||.title');

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('|| 操作符前后不能为空')), true);
      });

      test('合法的操作符使用不报错', () {
        final source = buildBaseSource().copyWith(
          ruleArticles: '.list@@.item',
          ruleTitle: '.title1||.title2',
          ruleDescription: '.desc1&&.desc2',
        );

        final errors = RssSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('警告级别校验', () {
      test('标准RSS源不检查规则警告', () {
        // 标准RSS源（无 ruleArticles）不需要自定义规则
        final source = buildBaseSource();

        final result = RssSourceRuleValidator.validate(source);

        expect(result.isValid, true);
        // 标准RSS源不应该有关于缺少规则的警告
        expect(result.warnings.any((w) => w.contains('ruleTitle')), false);
      });

      test('非标准源缺少标题规则时返回警告', () {
        // 非标准源（有 ruleArticles）需要自定义规则
        final source = buildBaseSource().copyWith(
          ruleArticles: '@css:.article',
        );

        final result = RssSourceRuleValidator.validate(source);

        expect(result.isValid, true); // 警告不阻止导入
        expect(result.warnings.any((w) => w.contains('ruleTitle')), true);
      });

      test('非标准源缺少链接规则时返回警告', () {
        final source = buildBaseSource().copyWith(
          ruleArticles: '@css:.article',
        );

        final result = RssSourceRuleValidator.validate(source);

        expect(result.warnings.any((w) => w.contains('ruleLink')), true);
      });
    });

    group('批量校验', () {
      test('validateSources 返回所有错误', () {
        final sources = [
          RssSource(sourceUrl: '', sourceName: '源1'),
          RssSource(sourceUrl: 'https://a.com', sourceName: ''),
          buildBaseSource(),
        ];

        final errors = RssSourceRuleValidator.validateSources(sources);

        expect(errors.length, 2); // 前两个有错误
      });
    });
  });
}
