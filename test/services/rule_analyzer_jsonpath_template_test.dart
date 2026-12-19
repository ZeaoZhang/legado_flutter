@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  group('RuleAnalyzer JSONPath Template Variable Tests', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test(r'应该从JSON中提取 {{$.field}} 格式的字段', () async {
      final json = '{"chapter_name": "第1话", "chapter_newid": "1004"}';

      final result = await analyzer.analyze(r'{{$.chapter_newid}}', json);

      expect(result, '1004');
    });

    test(r'应该在URL中替换 {{$.field}} 模板变量', () async {
      final json = '{"chapter_name": "第1话", "chapter_newid": "1004"}';

      // 模拟章节URL规则
      final url = r'https://example.com/chapter?id={{$.chapter_newid}}';

      final result = await analyzer.analyze(url, json);

      expect(result, 'https://example.com/chapter?id=1004');
    });

    test('应该支持跨行 JavaScript 模板', () async {
      final json = '{"chapter_newid": "1004"}';
      final rule = r'''https://example.com/chapter?id={{
java.getString('$.chapter_newid')
}}''';

      final result = await analyzer.analyze(rule, json);

      expect(result, 'https://example.com/chapter?id=1004');
    });

    test(r'应该同时处理 @get:{} 和 {{$.}} 变量', () async {
      // 先存储一个变量
      analyzer.putVariable('bid', '17745');

      final json = '{"chapter_name": "第1话", "chapter_newid": "1004"}';

      final url =
          r'https://example.com/api?comic_id=@get:{bid}&chapter_newid={{$.chapter_newid}}';

      final result = await analyzer.analyze(url, json);

      expect(
        result,
        'https://example.com/api?comic_id=17745&chapter_newid=1004',
      );
    });

    test('应该处理嵌套的JSON字段', () async {
      final json = '{"data": {"chapter_info": {"id": "2007", "title": "第2话"}}}';

      final result = await analyzer.analyze(
        r'{{$.data.chapter_info.id}}',
        json,
      );

      expect(result, '2007');
    });

    test(
      'single-brace JSONPath balances closing braces inside quoted filters',
      () async {
        const json = '{"items":[{"name":"x}y"},{"name":"other"}]}';

        final result = await analyzer.analyze(
          r'''{$.items[?(@.name == 'x}y')].name}''',
          json,
        );

        expect(result, 'x}y');
      },
    );

    test('应该处理Map类型的content', () async {
      final mapContent = {'chapter_name': '第1话', 'chapter_newid': '1004'};

      final result = await analyzer.analyze(r'{{$.chapter_newid}}', mapContent);

      expect(result, '1004');
    });

    test(r'应该在URL中同时替换多个 {{$.}} 变量', () async {
      final json =
          '{"chapter_name": "第1话", "chapter_newid": "1004", "price": "0"}';

      final url =
          r'https://example.com/api?id={{$.chapter_newid}}&name={{$.chapter_name}}&price={{$.price}}';

      final result = await analyzer.analyze(url, json);

      expect(result, 'https://example.com/api?id=1004&name=第1话&price=0');
    });

    test('当JSONPath查询失败时应该替换为空字符串', () async {
      final json = '{"chapter_name": "第1话"}';

      final url = r'https://example.com/api?id={{$.nonexistent}}';

      final result = await analyzer.analyze(url, json);

      expect(result, 'https://example.com/api?id=');
    });

    test('不应该将普通 {{key}} 变量当作JSONPath处理', () async {
      // 先存储一个普通变量
      analyzer.putVariable('myvar', 'myvalue');

      final json = '{"chapter_name": "第1话"}';

      final url = 'https://example.com/api?var={{myvar}}';

      final result = await analyzer.analyze(url, json);

      expect(result, 'https://example.com/api?var=myvalue');
    });

    test('应该处理复杂的kanman.com章节URL', () async {
      // 模拟完整的kanman.com章节URL构建流程
      analyzer.putVariable('bid', '17745');

      final chapterJson =
          '{"chapter_name": "第1话 神秘的黑玉1", "chapter_newid": "1004"}';

      final chapterUrl =
          r'https://m.kanman.com/api/getchapterinfov2?'
          r'product_id=1&productname=kmh&platformname=wap'
          r'&comic_id=@get:{bid}&chapter_newid={{$.chapter_newid}}'
          r'&isWebp=1&quality=low';

      final result = await analyzer.analyze(chapterUrl, chapterJson);

      expect(
        result,
        'https://m.kanman.com/api/getchapterinfov2?'
        'product_id=1&productname=kmh&platformname=wap'
        '&comic_id=17745&chapter_newid=1004'
        '&isWebp=1&quality=low',
      );
    });

    test(r'应该处理 ${url} 模板并剔除异常 url options 尾巴', () async {
      final json = '{"url":"1100000001","title":"无限神职"}';
      final rule =
          r'https://novel.html5.qq.com/qbread/api/book/all-chapter?bookId=${url}`,{headers:["referer:https://novel.html5.qq.com"]})}}';

      final result = await analyzer.analyze(rule, json);

      expect(
        result,
        'https://novel.html5.qq.com/qbread/api/book/all-chapter?bookId=1100000001',
      );
    });

    test(r'应该支持 ${a||b} 备选变量并回退到已存储变量', () async {
      analyzer.putVariable('bid', '1151747895');
      final json = '{"title":"无尽寒冬"}';
      final rule = r'https://example.com/toc?bookId=${url||bid}';

      final result = await analyzer.analyze(rule, json);

      expect(result, 'https://example.com/toc?bookId=1151747895');
    });

    test(r'应该处理JSONPath数组索引 {{$.data.[0]}}', () async {
      final json = '{"data": [{"id": "first"}, {"id": "second"}]}';

      final result = await analyzer.analyze(r'{{$.data.[0].id}}', json);

      expect(result, 'first');
    });

    test(r'应该支持模板内 || 运算符 {{$.field1||$.field2}}', () async {
      // 模拟纵横中文网的 kind 规则场景
      // 第一个字段存在时使用第一个
      final json1 =
          '{"cateFineName": "玄幻", "categoryName": "仙侠", "latestChapterName": "第100章"}';
      final rule = r'{{$.cateFineName||$.categoryName}}';

      final result1 = await analyzer.analyze(rule, json1);
      expect(result1, '玄幻'); // 第一个字段存在，使用第一个

      // 第一个字段不存在时使用第二个
      final json2 = '{"categoryName": "仙侠", "latestChapterName": "第100章"}';
      final result2 = await analyzer.analyze(rule, json2);
      expect(result2, '仙侠'); // 第一个字段不存在，使用第二个
    });

    test(r'应该支持多个模板变量各自包含 || 运算符', () async {
      // 模拟纵横中文网的 kind 规则：多个模板在一行
      final json = '{"cateFineName": "玄幻", "latestChapterTime": "2024-01-01"}';
      final rule =
          r'{{$.cateFineName||$.categoryName}}-{{$.latestChapterTime||$.orderColumnInfo}}';

      final result = await analyzer.analyze(rule, json);
      expect(result, '玄幻-2024-01-01');
    });

    test(r'应该支持单花括号格式 {$.field1||$.field2}', () async {
      final json = '{"cateFineName": "玄幻", "categoryName": "仙侠"}';
      final rule = r'{$.cateFineName||$.categoryName}';

      final result = await analyzer.analyze(rule, json);
      expect(result, '玄幻');

      // 第一个字段不存在时
      final json2 = '{"categoryName": "仙侠"}';
      final result2 = await analyzer.analyze(rule, json2);
      expect(result2, '仙侠');
    });

    test('应该处理 || 中所有字段都不存在的情况', () async {
      final json = '{"otherField": "value"}';
      // 纯模板规则，所有备选都不存在时返回空字符串
      final rule = r'{{$.cateFineName||$.categoryName}}';

      final result = await analyzer.analyze(rule, json);
      // 所有备选都不存在时，模板被替换为空字符串
      expect(result, '');
    });

    test(r"应该处理 {{java.getString('$.xxx')}} 格式的 JS 模板", () async {
      // 模拟松鹤阅读的 kind 规则场景
      final json = '{"isfinish": "true", "userscore": "9.5"}';

      // 测试简单的 java.getString
      final rule1 = r"{{java.getString('$.isfinish')}}";
      final result1 = await analyzer.analyze(rule1, json);
      expect(result1, 'true');

      // 测试带三元运算符的 JS 表达式
      final rule2 = r"{{java.getString('$.isfinish')=='true'?'已完结':'连载中'}}";
      final result2 = await analyzer.analyze(rule2, json);
      expect(result2, '已完结');

      // 测试另一个分支
      final json2 = '{"isfinish": "false", "userscore": "8.0"}';
      final result3 = await analyzer.analyze(rule2, json2);
      expect(result3, '连载中');
    });

    test(
      'high-level JS templates balance nested objects and regex literals',
      () async {
        const content = '{}';
        final nested = await analyzer.analyze(
          r'https://example.com/book/{{({outer:{id:7}}).outer.id}}',
          content,
        );
        final regex = await analyzer.analyze(
          r'{{/[}}]/.test("}") ? "yes" : "no"}}',
          content,
        );

        expect(nested, 'https://example.com/book/7');
        expect(regex, 'yes');
      },
    );

    test(
      'multiple JS templates preserve Legacy reverse side-effect order',
      () async {
        analyzer.clearVariables();
        const json = '{}';
        const rule = r"{{java.put('seq','A')}}{{java.get('seq')}}";

        final result = await analyzer.analyze(rule, json);
        final storedValue = await analyzer.analyze('@get:{seq}', '');

        expect(result, 'A');
        expect(storedValue, 'A');
      },
    );

    test('应该处理多个 JS 模板组合', () async {
      final json = '{"userscore": "9.5", "subject": "玄幻", "isfinish": "true"}';

      // 多个 JS 模板在一行（类似松鹤阅读的 kind 规则）
      // 注意：使用 \\n 作为分隔符（规则中的字面量换行符）
      final rule =
          r"{{java.getString('$.userscore')}}分\n{{java.getString('$.subject')}}\n{{java.getString('$.isfinish')=='true'?'已完结':'连载中'}}";

      final result = await analyzer.analyze(rule, json);
      // 规则中的 \n 是字面量字符串，不会被转换为换行符
      expect(result, r'9.5分\n玄幻\n已完结');
    });
  });
}
