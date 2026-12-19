@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  group(r'RuleAnalyzer JSONPath 递归下降（$..）兼容测试', () {
    late RuleAnalyzer analyzer;

    setUp(() {
      analyzer = RuleAnalyzer();
    });

    test(r'支持书源常见 chapterList 规则：<js> 包装 + $.. + || 兜底', () async {
      const json =
          '{"success":true,"info":{"episodes":{"ft":[],"music":[],"episode":[{"id":1758159,"name":"雨中月与守护光","sound_id":12101536}]}}}';

      const rule =
          "<js>'['+result+']'</js>\n\$..info.episodes.episode[*]||\$..info.episodes.music[*]||\$.[*]";

      final result = await analyzer.analyze(rule, json);

      expect(result, isA<List>());
      final list = result as List;
      expect(list.length, 1);
      expect(list.first, isA<Map>());
      expect((list.first as Map)['sound_id'], 12101536);
    });
  });
}
