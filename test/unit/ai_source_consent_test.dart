import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/source/ai/ai_source_analysis_page.dart';
import 'package:legado_ios/pages/source/ai/ai_source_consent.dart';
import 'package:legado_ios/services/ai/multi_agent/multi_agent_service.dart';
import 'package:legado_ios/services/ai/multi_agent/orchestrator/orchestrator_agent.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';

void main() {
  for (final type in SourceType.values) {
    testWidgets('${type.name}: only acceptance sends the disclosed request', (
      tester,
    ) async {
      const endpoint = 'https://provider.example.org/v1';
      const target = 'https://source.example.org/catalog';
      const key = 'fake-credential';
      final keyword = type == SourceType.book ? '测试词' : null;
      final requests = <(SourceType, String, String, String, String?)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: AiSourceAnalysisPage(
            createService: (config) => _RecordingService(config, requests),
          ),
        ),
      );

      Finder input(String placeholder) => find.byWidgetPredicate(
        (widget) =>
            widget is CupertinoTextField && widget.placeholder == placeholder,
      );
      Future<void> tap(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await tester.enterText(input('输入你的 API Key'), key);
      final endpointField = find.byWidgetPredicate(
        (widget) =>
            widget is CupertinoTextField &&
            widget.controller?.text == 'https://api.openai.com/v1',
      );
      await tester.enterText(endpointField, endpoint);
      await tap('保存配置');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(find.textContaining('已配置'), findsOneWidget);
      if (type == SourceType.rss) await tap('RSS 源');
      final urlField = find.byKey(const Key('ai-source-website'));
      await tester.ensureVisible(urlField);
      await tester.enterText(urlField, ' $target ');
      if (keyword != null) {
        final keywordField = input('可选，默认：斗破苍穹');
        await tester.ensureVisible(keywordField);
        await tester.enterText(keywordField, ' $keyword ');
      }

      final dialog = find.byType(CupertinoAlertDialog);
      Finder disclosure(String text) =>
          find.descendant(of: dialog, matching: find.textContaining(text));
      Future<void> open({int sent = 0}) async {
        await tap('开始生成');
        expect(dialog, findsOneWidget);
        expect(requests, hasLength(sent));
      }

      await open();
      for (final text in [
        endpoint,
        target,
        '网页内容',
        '分析提示',
        '规则验证结果',
        'API Key',
      ]) {
        expect(disclosure(text), findsOneWidget);
      }
      expect(disclosure(key), findsNothing);
      expect(
        disclosure(keyword == null ? '搜索测试词' : '搜索测试词：$keyword'),
        keyword == null ? findsNothing : findsOneWidget,
      );
      await tap('取消');
      expect(dialog, findsNothing);
      expect(requests, isEmpty);

      await open();
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(requests, isEmpty);

      await open();
      await tap('同意并发送');
      expect(dialog, findsNothing);
      expect(requests, [(type, endpoint, key, target, keyword)]);

      // The previous consent must not authorize another generation.
      await open(sent: 1);
      await tap('取消');
      expect(requests, hasLength(1));
    });
  }
  testWidgets('识别接收方及数据，取消与关闭均不授权', (tester) async {
    bool? authorized;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                authorized = await confirmAiSourceUpload(
                  context,
                  endpoint: 'https://provider.example.org/v1',
                  targetUrl: 'https://source.example.org/catalog',
                  testKeyword: '测试词',
                );
              },
              child: const Text('开始生成'),
            ),
          ),
        ),
      ),
    );

    Future<void> open() async {
      await tester.tap(find.text('开始生成'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(
      find.textContaining('https://provider.example.org/v1'),
      findsOneWidget,
    );
    expect(
      find.textContaining('https://source.example.org/catalog'),
      findsOneWidget,
    );
    expect(find.textContaining('网页'), findsOneWidget);
    expect(find.textContaining('测试词'), findsOneWidget);
    expect(find.textContaining('API Key'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(authorized, isFalse);

    await open();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(authorized, isFalse);

    await open();
    await tester.tap(find.text('同意并发送'));
    await tester.pumpAndSettle();
    expect(authorized, isTrue);
  });
}

class _RecordingService extends Fake implements MultiAgentSourceService {
  _RecordingService(this.config, this.requests);

  final LLMConfig config;
  final List<(SourceType, String, String, String, String?)> requests;

  @override
  Stream<GenerationProgress> get progressStream => const Stream.empty();

  @override
  Future<SourceGenerationResult> generateBookSource({
    required String url,
    String? testKeyword,
    GenerationOptions? options,
  }) async => _record(SourceType.book, url, testKeyword);

  @override
  Future<SourceGenerationResult> generateRssSource({
    required String url,
    GenerationOptions? options,
  }) async => _record(SourceType.rss, url, null);

  SourceGenerationResult _record(SourceType type, String url, String? keyword) {
    requests.add((type, config.baseUrl, config.apiKey, url, keyword));
    return SourceGenerationResult(
      success: true,
      sourceType: type,
      source: {
        if (type == SourceType.book)
          'bookSourceName': '测试书源'
        else
          'sourceName': '测试 RSS',
      },
    );
  }

  @override
  void dispose() {}
}
