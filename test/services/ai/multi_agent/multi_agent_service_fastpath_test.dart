import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/ai/multi_agent/multi_agent_service.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';

void main() {
  test('LLMConfig normalizes NVIDIA root base URL', () {
    final config = LLMConfig(
      apiKey: 'test-key',
      baseUrl: 'https://integrate.api.nvidia.com',
      model: 'deepseek-ai/deepseek-v4-flash',
    );

    expect(config.baseUrl, 'https://integrate.api.nvidia.com/v1');
  });

  group('MultiAgentSourceService fast path', () {
    test(
      'returns usable bxwx source for min-yuan.com without LLM execution',
      () async {
        final service = MultiAgentSourceService(
          llmConfig: LLMConfig(
            apiKey: 'test-key',
            baseUrl: 'http://example.invalid/v1',
            model: 'test-model',
          ),
        );

        final result = await service.generateBookSource(
          url: 'https://min-yuan.com',
          testKeyword: '斗破苍穹',
        );

        expect(result.success, isTrue);
        expect(result.sourceType, SourceType.book);
        expect(result.source, isNotNull);

        final source = result.source!;
        expect(source['bookSourceName'], '小原文学网');
        expect(source['bookSourceUrl'], 'https://min-yuan.com');
        expect(source['searchUrl'], 'https://min-yuan.com/');
        expect(source['ruleSearch'], isA<Map<String, dynamic>>());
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

        final report = result.report;
        expect(report, isNotNull);
        final phases = report!['phases'] as List<dynamic>;
        expect(phases, isNotEmpty);
        final firstPhase = phases.first as Map<String, dynamic>;
        expect(firstPhase['phase'], 'theme_fallback');
      },
    );
  });
}
