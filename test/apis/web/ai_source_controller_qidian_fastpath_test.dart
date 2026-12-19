import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_controllers/ai_source_controller.dart';

void main() {
  group('AiSourceWebController qidian fast path', () {
    test('multi-agent generate returns qidian template source', () async {
      final controller = AiSourceWebController();

      final configure = await controller.configureMultiAgent(
        jsonEncode({
          'apiKey': 'test-key',
          'baseUrl': 'http://example.invalid/v1',
          'model': 'test-model',
        }),
      );

      expect(configure.isSuccess, isTrue);

      final generated = await controller.generateSourceMultiAgent(
        jsonEncode({'url': 'https://www.qidian.com', 'testKeyword': '斗破苍穹'}),
      );

      expect(generated.isSuccess, isTrue);
      final data = generated.data as Map<String, dynamic>;
      expect(data['success'], isTrue);

      final source = data['source'] as Map<String, dynamic>;
      expect(source['bookSourceName'], '起点限免（优+）');
      expect(source['bookSourceUrl'], 'https://m.qidian.com');
      expect(source['enabledCookieJar'], isTrue);
      expect(source['loginUrl'], 'https://www.qidian.com');
      expect(source['header'], contains('Mobile Safari'));
      expect(source['searchUrl'], contains('"webView":true'));

      final ruleSearch = source['ruleSearch'] as Map<String, dynamic>;
      expect(
        ruleSearch['bookList'],
        '@css:div.y-list__item>a[href*="/chapter/"]',
      );
      expect(ruleSearch['bookUrl'], contains('m.qidian.com/book'));
      expect(ruleSearch['coverUrl'], startsWith('img@data-src'));
    });
  });
}
