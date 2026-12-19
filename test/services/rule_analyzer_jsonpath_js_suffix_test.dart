@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer JSONPath + <js> 后缀测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test(r'应支持 $.path<js>...</js> 且 java.getString 能从 src 回退读取', () async {
      const jsonResponse = r'''
{
  "data": {
    "freeContUrlPrefix": "https://free.example.com",
    "shortContUrlPrefix": "https://short.example.com",
    "chapterList": [
      {
        "volumeList": [
          {
            "chapterName": "第一章",
            "contUrlSuffix": "/c1",
            "shortContUrlSuffix": "/s1",
            "chapterPrice": 0
          }
        ]
      }
    ]
  }
}
''';

      const rule =
          r"$.data.chapterList[0].volumeList<js>java.put('freeUrlPre',java.getString('$.data.freeContUrlPrefix'));java.put('shortUrlPre',java.getString('$.data.shortContUrlPrefix'));result</js>";

      final result = await analyzer.analyze(rule, jsonResponse);
      expect(result, isNotNull);

      // 关键：这两个变量必须能从整段 JSON（src）读取到
      expect(
        analyzer.getVariable('freeUrlPre'),
        equals('https://free.example.com'),
      );
      expect(
        analyzer.getVariable('shortUrlPre'),
        equals('https://short.example.com'),
      );
    });
  });
}
