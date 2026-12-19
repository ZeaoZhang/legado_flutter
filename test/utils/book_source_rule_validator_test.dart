import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/book_source_rule_validator.dart';

void main() {
  group('BookSourceRuleValidator', () {
    BookSource buildBaseSource() {
      return BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
      );
    }

    group('必填字段校验', () {
      test('bookSourceUrl 为空时返回错误', () {
        final source = BookSource(bookSourceUrl: '', bookSourceName: '测试书源');

        final result = BookSourceRuleValidator.validate(source);

        expect(result.isValid, false);
        expect(result.errors.any((e) => e.contains('bookSourceUrl')), true);
      });

      test('bookSourceName 为空时返回错误', () {
        final source = BookSource(
          bookSourceUrl: 'https://example.com',
          bookSourceName: '',
        );

        final result = BookSourceRuleValidator.validate(source);

        expect(result.isValid, false);
        expect(result.errors.any((e) => e.contains('bookSourceName')), true);
      });

      test('必填字段都有值时通过校验', () {
        final source = buildBaseSource();

        final result = BookSourceRuleValidator.validate(source);

        expect(result.isValid, true);
        expect(result.errors, isEmpty);
      });
    });

    group('模板语法校验', () {
      test('合法规则不返回错误', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(
            name: '{{@css:.title}}',
            bookList: '@css:.list',
          ),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test('不支持的 \${} 模板会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: r'${bookName}'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('包含不支持的 \${} 模板')), true);
      });

      test('{{}} 模板不成对会报错', () {
        final source = buildBaseSource().copyWith(
          ruleContent: ContentRule(content: '{{name'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('{{}} 模板不成对')), true);
      });

      test('JS 规则跳过模板校验', () {
        final source = buildBaseSource().copyWith(
          ruleContent: ContentRule(webJs: '@js: return "{{";'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test(r'含 JS 代码块的复合规则不误报 ${} 模板', () {
        final source = buildBaseSource().copyWith(
          ruleToc: TocRule(
            chapterUrl: '{{\$.itemId}}\\n<js>result = `data:\${result}`</js>',
          ),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('JavaScript 规则校验', () {
      test('<js> 和 </js> 不成对会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '<js>return "test"'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('<js> 和 </js> 标签不成对')), true);
      });

      test('@js: 后缺少代码会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@js:'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@js: 后缺少 JavaScript 代码')), true);
      });

      test('合法的 JS 规则不报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@js: return result.title'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test('合法的 <js>...</js> 规则不报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '<js>return result.title</js>'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('规则前缀校验', () {
      test('validateRuleText 可直接校验单个编辑字段', () {
        final errors = BookSourceRuleValidator.validateRuleText('@css:');

        expect(errors, contains('@css: 后缺少 CSS 选择器'));
      });

      test('@css: 后缺少选择器会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@css:'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@css: 后缺少 CSS 选择器')), true);
      });

      test('@xpath: 后缺少表达式会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@xpath:'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@xpath: 后缺少 XPath 表达式')), true);
      });

      test('@json: 后缺少表达式会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@json:'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@json: 后缺少 JSONPath 表达式')), true);
      });

      test('@get:{} 中缺少变量名会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@get:{}'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@get:{} 中缺少变量名')), true);
      });

      test('合法的规则前缀不报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(
            bookList: '@css:.book-list',
            name: '@xpath://div[@class="title"]/text()',
            author: r'@json:$.author',
          ),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('正则替换语法校验', () {
      test('## 后的正则表达式语法错误会报错', () {
        final source = buildBaseSource().copyWith(
          ruleContent: ContentRule(content: '.content@html##[invalid regex'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('## 后的正则表达式语法错误')), true);
      });

      test('合法的 ## 正则替换不报错', () {
        final source = buildBaseSource().copyWith(
          ruleContent: ContentRule(content: '.content@html##<br>##\\n'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('操作符校验', () {
      test('@@ 操作符前后为空会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '@@.title'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('@@ 操作符前后不能为空')), true);
      });

      test('&& 操作符前后为空会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '.title&&'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('&& 操作符前后不能为空')), true);
      });

      test('|| 操作符前后为空会报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(name: '||.title'),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('|| 操作符前后不能为空')), true);
      });

      test('合法的操作符使用不报错', () {
        final source = buildBaseSource().copyWith(
          ruleSearch: SearchRule(
            bookList: '.list@@.item',
            name: '.title1||.title2',
            author: '.author1&&.author2',
          ),
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });
    });

    group('exploreUrl 兼容校验', () {
      test('JSON 配置格式不应按行误判模板错误', () {
        final source = buildBaseSource().copyWith(
          exploreUrl: '''[
  {"title":"分类","url":"/list/{{page}}.html","style":{"layout_flexGrow":1}}
]''',
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test('多行 @js: 配置不应误报缺少代码', () {
        final source = buildBaseSource().copyWith(
          exploreUrl: '@js:\\nvar arr = [];\\nJSON.stringify(arr)',
        );

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors, isEmpty);
      });

      test('传统 标题::URL 格式仍会校验 URL 规则片段', () {
        final source = buildBaseSource().copyWith(exploreUrl: '分类::{{page');

        final errors = BookSourceRuleValidator.validateSource(source);
        expect(errors.any((e) => e.contains('{{}} 模板不成对')), true);
      });
    });

    group('警告级别校验', () {
      test('缺少搜索地址时返回警告', () {
        final source = buildBaseSource();

        final result = BookSourceRuleValidator.validate(source);

        expect(result.isValid, true); // 警告不阻止导入
        expect(result.warnings.any((w) => w.contains('searchUrl')), true);
      });

      test('缺少目录规则时返回警告', () {
        final source = buildBaseSource();

        final result = BookSourceRuleValidator.validate(source);

        expect(result.warnings.any((w) => w.contains('ruleToc')), true);
      });

      test('缺少正文规则时返回警告', () {
        final source = buildBaseSource();

        final result = BookSourceRuleValidator.validate(source);

        expect(result.warnings.any((w) => w.contains('ruleContent')), true);
      });
    });

    group('批量校验', () {
      test('validateSources 返回所有错误', () {
        final sources = [
          BookSource(bookSourceUrl: '', bookSourceName: '源1'),
          BookSource(bookSourceUrl: 'https://a.com', bookSourceName: ''),
          buildBaseSource(),
        ];

        final errors = BookSourceRuleValidator.validateSources(sources);

        expect(errors.length, 2); // 前两个有错误
      });
    });
  });
}
