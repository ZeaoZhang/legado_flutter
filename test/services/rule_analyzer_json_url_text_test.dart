@Tags(['js'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer - JSON 内容下的 URL 文本规则', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
      analyzer.clearVariables();
    });

    test('相对路径 + JSONPath 模板不应被当作 JSONPath 解析', () async {
      final jsonContent = jsonEncode({'novelId': 'erY8BE'});

      final result = await analyzer.analyze(
        '/novel/{{\$.novelId}}/chapters?readNum=1',
        jsonContent,
      );

      expect(result, isA<String>());
      expect(result, equals('/novel/erY8BE/chapters?readNum=1'));
    });

    test('绝对 URL + JSONPath 模板应直接返回拼接后的文本', () async {
      final jsonContent = jsonEncode({'novelId': 'erY8BE'});

      final result = await analyzer.analyze(
        'http://api.example.com/novel/{{\$.novelId}}?isSearch=1',
        jsonContent,
      );

      expect(result, isA<String>());
      expect(result, equals('http://api.example.com/novel/erY8BE?isSearch=1'));
    });
  });
}
