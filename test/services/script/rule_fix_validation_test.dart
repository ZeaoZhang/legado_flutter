/// AnalyzeByJSoup 规则修复验证测试

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_jsoup.dart';

void main() {
  group('AnalyzeByJSoup 修复场景验证', () {
    group('children.N 语法', () {
      test('children.0@text 应返回第一个子节点文本', () async {
        // HTML解析后body的children是[div]，div的children是[span, span, span]
        // 所以需要 div@children.0@text
        const html = '<div><span>A</span><span>B</span><span>C</span></div>';
        final analyzer = AnalyzeByJSoup(html);

        final result = await analyzer.getString('div@children.0@text');

        expect(result, equals('A'));
      });

      test('children.1@text 应返回第二个子节点文本', () async {
        const html = '<div><span>A</span><span>B</span><span>C</span></div>';
        final analyzer = AnalyzeByJSoup(html);

        final result = await analyzer.getString('div@children.1@text');

        expect(result, equals('B'));
      });

      test('children.-1@text 应返回最后一个子节点文本', () async {
        const html = '<div><span>A</span><span>B</span><span>C</span></div>';
        final analyzer = AnalyzeByJSoup(html);

        final result = await analyzer.getString('div@children.-1@text');

        expect(result, equals('C'));
      });
    });

    group('tag.xxx.yyy 复合条件', () {
      test('tag.div.odd@text 应仅匹配带 odd 类名的 div', () async {
        const html =
            '<div class="odd">A</div><div class="even">B</div><div class="odd special">C</div>';
        final analyzer = AnalyzeByJSoup(html);

        final result = await analyzer.getStringList('tag.div.odd@text');

        expect(result, equals(['A', 'C']));
      });
    });

    group('复杂索引语法', () {
      test('li[0:3]@text 应返回区间范围内的文本列表 (左闭右闭)', () async {
        const html =
            '<ul><li>0</li><li>1</li><li>2</li><li>3</li><li>4</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // 当前实现是左闭右闭区间
        final result = await analyzer.getStringList('li[0:3]@text');

        expect(result, equals(['0', '1', '2', '3']));
      });

      test('li[-1]@text 应返回最后一个匹配项', () async {
        const html =
            '<ul><li>0</li><li>1</li><li>2</li><li>3</li><li>4</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        final result = await analyzer.getString('li[-1]@text');

        expect(result, equals('4'));
      });

      test('li[0,2,4]@text 应返回指定索引集合', () async {
        const html =
            '<ul><li>0</li><li>1</li><li>2</li><li>3</li><li>4</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        final result = await analyzer.getStringList('li[0,2,4]@text');

        expect(result, equals(['0', '2', '4']));
      });
    });

    group('CSS 伪类选择器（通过索引语法实现）', () {
      // 注：CSS 伪类选择器 :eq(), :first, :last 在 html 包中未实现
      // 使用索引语法作为替代方案

      test('通过索引语法实现 :eq(1) 的效果', () async {
        const html = '<ul><li>A</li><li>B</li><li>C</li><li>D</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // 使用索引语法 [1] 代替 :eq(1)
        final result = await analyzer.getString('li[1]@text');

        expect(result, equals('B'));
      });

      test('通过索引语法实现 :first 的效果', () async {
        const html = '<ul><li>A</li><li>B</li><li>C</li><li>D</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // 使用索引语法 [0] 代替 :first
        final result = await analyzer.getString('li[0]@text');

        expect(result, equals('A'));
      });

      test('通过索引语法实现 :last 的效果', () async {
        const html = '<ul><li>A</li><li>B</li><li>C</li><li>D</li></ul>';
        final analyzer = AnalyzeByJSoup(html);

        // 使用索引语法 [-1] 代替 :last
        final result = await analyzer.getString('li[-1]@text');

        expect(result, equals('D'));
      });
    });
  });
}
