import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_controllers/ai_source_controller.dart';

void main() {
  group('AiSourceWebController fast path', () {
    test('config normalizes NVIDIA root base URL to OpenAI-compatible v1', () async {
      final controller = AiSourceWebController();

      final configure = await controller.configureApi(
        jsonEncode({
          'apiKey': 'test-key',
          'baseUrl': 'https://integrate.api.nvidia.com',
          'model': 'deepseek-ai/deepseek-v4-flash',
        }),
      );

      expect(configure.isSuccess, isTrue);
      final data = configure.data as Map<String, dynamic>;
      expect(data['baseUrl'], 'https://integrate.api.nvidia.com/v1');

      final status = await controller.getConfigStatus();
      final statusData = status.data as Map<String, dynamic>;
      expect(statusData['baseUrl'], 'https://integrate.api.nvidia.com/v1');
    });

    test('provider test surfaces sanitized upstream failures', () async {
      final controller = AiSourceWebController();

      final configure = await controller.configureApi(
        jsonEncode({
          'apiKey': 'sk-test-secret',
          'baseUrl': 'https://example.invalid/v1',
          'model': 'test-model',
        }),
      );

      expect(configure.isSuccess, isTrue);

      final tested = await controller.testConnection();

      expect(tested.isSuccess, isFalse);
      expect(tested.errorMsg, contains('连接失败'));
      expect(tested.errorMsg, isNot(contains('sk-test-secret')));
      expect(tested.data, isA<Map<String, dynamic>>());
      final data = tested.data as Map<String, dynamic>;
      expect(data['success'], isFalse);
      expect(data['error'], isNot(contains('sk-test-secret')));
    }, timeout: const Timeout(Duration(seconds: 45)));

    test('multi-agent generate returns bxwx source for min-yuan.com', () async {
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
        jsonEncode({'url': 'https://min-yuan.com', 'testKeyword': '斗破苍穹'}),
      );

      expect(generated.isSuccess, isTrue);
      final data = generated.data as Map<String, dynamic>;
      expect(data['success'], isTrue);
      expect(data['mode'], 'multi-agent');

      final source = data['source'] as Map<String, dynamic>;
      expect(source['bookSourceName'], '小原文学网');
      expect(source['bookSourceUrl'], 'https://min-yuan.com');
      expect(
        (source['ruleSearch'] as Map<String, dynamic>)['bookList'],
        '@css:div.content ul li',
      );
      expect(
        (source['ruleToc'] as Map<String, dynamic>)['chapterList'],
        '@css:#newlist dd',
      );
      expect(
        (source['ruleContent'] as Map<String, dynamic>)['content'],
        '@css:#booktxt@text',
      );
    });
  });
}
