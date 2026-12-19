import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/analyze_by_jsoup.dart';

void main() {
  test(
    'Test .other@object@a:nth-of-type(1)@text parsing with AnalyzeByJSoup',
    () async {
      // 模拟QQ阅读页面的HTML结构
      final htmlContent = '''
<div class="result-item">
  <a class="wrap">
    <div class="content">
      <h4 class="title">怀了死对头的崽怎么办</h4>
      <p class="other">
        <object>
          <a href="/author1" target="_blank">三月棠墨</a>
          <a href="/cate1" target="_blank">豪门</a>
        </object>
        <span>·连载</span>
        <span>·4.6万字</span>
      </p>
    </div>
  </a>
</div>
''';

      final analyzer = AnalyzeByJSoup(htmlContent);

      // 测试完整规则
      final rule = '.other@object@a:nth-of-type(1)@text';
      print('Testing rule: $rule');

      final result = await analyzer.getString(rule);
      print('Result: $result');

      expect(result, isNotNull);
      expect(result, equals('三月棠墨'));

      // 测试分步规则
      print('\n--- Step by step test ---');

      // Step 1: 获取 .other 元素
      final elements1 = await analyzer.getElements('.other');
      print('Step 1 (.other): found ${elements1.length} elements');
      expect(elements1.length, equals(1));

      // Step 2: 在 .other 中获取 object
      final analyzer2 = AnalyzeByJSoup(elements1.first);
      final elements2 = await analyzer2.getElements('object');
      print('Step 2 (object): found ${elements2.length} elements');
      expect(elements2.length, equals(1));

      // Step 3: 在 object 中获取 a:nth-of-type(1)
      final analyzer3 = AnalyzeByJSoup(elements2.first);
      final elements3 = await analyzer3.getElements('a:nth-of-type(1)');
      print('Step 3 (a:nth-of-type(1)): found ${elements3.length} elements');
      expect(elements3.length, equals(1));

      // Step 4: 获取文本
      final text = elements3.first.text;
      print('Step 4 (text): $text');
      expect(text, equals('三月棠墨'));
    },
  );

  test('Test various pseudo-class selectors', () async {
    final htmlContent = '''
<div class="container">
  <p>第一段</p>
  <p>第二段</p>
  <p>第三段</p>
  <span>span1</span>
  <span>span2</span>
</div>
''';

    final analyzer = AnalyzeByJSoup(htmlContent);

    // 测试 :nth-of-type(2)
    var result = await analyzer.getString('.container@p:nth-of-type(2)@text');
    print(':nth-of-type(2) result: $result');
    expect(result, equals('第二段'));

    // 测试 :first-of-type
    result = await analyzer.getString('.container@p:first-of-type@text');
    print(':first-of-type result: $result');
    expect(result, equals('第一段'));

    // 测试 :last-of-type
    result = await analyzer.getString('.container@p:last-of-type@text');
    print(':last-of-type result: $result');
    expect(result, equals('第三段'));

    // 测试 :nth-child(1)
    result = await analyzer.getString('.container@span:nth-child(1)@text');
    print(':nth-child(1) for span result: $result');
    expect(result, equals('span1'));
  });
}
