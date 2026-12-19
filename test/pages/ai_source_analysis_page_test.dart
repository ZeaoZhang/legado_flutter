import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/source/ai/ai_source_analysis_page.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/ai/multi_agent/multi_agent_service.dart';
import 'package:legado_ios/services/ai/multi_agent/orchestrator/orchestrator_agent.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

const _target = 'https://fiction.example.org/catalog';
const _generatedUrl = 'https://fiction.example.org';

void main() {
  testWidgets('窄屏、深色和双倍字号下可以配置并选择 RSS 源', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = _MockGenerator();
    await _pumpPage(tester, service: service, dark: true, textScale: 2);
    final key = _field('ai-source-api-key');

    expect(tester.widget<CupertinoTextField>(key).obscureText, isTrue);
    await _tap(tester, '保存配置');
    expect(find.text('请输入 API Key'), findsOneWidget);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    await _configure(tester);
    expect(key, findsNothing);
    expect(find.textContaining('已配置'), findsOneWidget);

    await _tap(tester, 'API 配置');
    expect(key, findsOneWidget);
    await _tap(tester, 'API 配置');
    expect(key, findsNothing);
    await _tap(tester, 'RSS 源');
    expect(_field('ai-source-keyword'), findsNothing);
    final urlField = _field('ai-source-website');
    expect(
      tester.widget<CupertinoTextField>(urlField).keyboardType,
      TextInputType.url,
    );
    await tester.ensureVisible(urlField);
    await tester.pump();
    expect(tester.getSize(urlField).height, greaterThanOrEqualTo(44));
    expect(tester.takeException(), isNull);
  });

  testWidgets('生成中的阶段与失败提示留在页面，重试仍需确认', (tester) async {
    final service = _MockGenerator();
    await _pumpPage(tester, service: service);
    await _configure(tester);
    await _enterWebsite(tester, _target);

    await _tap(tester, '开始生成');
    expect(service.requests, isEmpty);
    await tester.tap(find.text('同意并发送'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    service.progress.add(
      GenerationProgress(
        phase: GenerationPhase.validating,
        message: 'unused',
        timestamp: DateTime(2026),
      ),
    );
    await tester.pump();
    expect(find.text('正在验证规则…'), findsOneWidget);
    expect(
      tester.widget<CupertinoTextField>(_field('ai-source-website')).enabled,
      isFalse,
    );
    expect(find.text('开始生成'), findsNothing);

    service.result.complete(
      const SourceGenerationResult(
        success: false,
        sourceType: SourceType.book,
        error: '未找到可用规则',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未找到可用规则'), findsOneWidget);
    expect(find.byType(CupertinoAlertDialog), findsNothing);
    expect(
      tester.widget<CupertinoTextField>(_field('ai-source-website')).enabled,
      isTrue,
    );
    await _tap(tester, '开始生成');
    expect(find.byType(CupertinoAlertDialog), findsOneWidget);
    await _tap(tester, '取消');
    expect(service.requests, [(SourceType.book, _target, '斗破苍穹')]);
  });

  for (final type in SourceType.values) {
    testWidgets('${type.name} 结果可复制与导入，切换生成类型不改变现有结果类型', (tester) async {
      late Database database;
      late TestEnvironment environment;
      final db = DatabaseService.instance;
      await tester.runAsync(() async {
        environment = await TestEnvironment.setup();
        database = await openDatabase(inMemoryDatabasePath, version: 1);
        await db.recreateSchemaForTest(database);
        await db.setTestDatabase(database);
      });
      addTearDown(() async {
        db.clearTestDatabase();
        await database.close();
        await environment.tearDown();
      });
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final isBook = type == SourceType.book;
      final service = _MockGenerator()
        ..result.complete(
          SourceGenerationResult(
            success: true,
            sourceType: type,
            source: isBook
                ? {'bookSourceName': '测试书源', 'bookSourceUrl': _generatedUrl}
                : {
                    'sourceName': '测试订阅',
                    'sourceUrl': _generatedUrl,
                    'ruleTitle': 'h2@text',
                    'ruleDate': 'time@text',
                  },
          ),
        );
      await _pumpPage(tester, service: service);
      await _configure(tester);
      if (!isBook) await _tap(tester, 'RSS 源');
      await _enterWebsite(tester, _target);
      await _tap(tester, '开始生成');
      await _tap(tester, '同意并发送');

      expect(find.text(isBook ? '生成的书源' : '生成的 RSS 源'), findsOneWidget);
      expect(find.text('测试'), isBook ? findsOneWidget : findsNothing);
      await _tap(tester, isBook ? 'RSS 源' : '书源');
      expect(find.text('测试'), isBook ? findsOneWidget : findsNothing);
      await _tap(tester, '复制');
      expect(copied, contains(_generatedUrl));
      expect(find.text('已复制到剪贴板'), findsOneWidget);

      final importButton = find.text('导入');
      await tester.ensureVisible(importButton);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(importButton);
        if (isBook) {
          final source = await BookSourceRepository().getBookSourceByUrl(
            _generatedUrl,
          );
          expect(source?.bookSourceName, '测试书源');
          expect(
            await RssSourceRepository.instance.getSourceByUrl(_generatedUrl),
            isNull,
          );
        } else {
          final source = await RssSourceRepository.instance.getSourceByUrl(
            _generatedUrl,
          );
          expect(source?.sourceName, '测试订阅');
          expect(source?.ruleTitle, 'h2@text');
          expect(source?.rulePubDate, 'time@text');
          expect(
            await BookSourceRepository().getBookSourceByUrl(_generatedUrl),
            isNull,
          );
        }
      });
      await tester.pumpAndSettle();
      expect(find.text(isBook ? '书源已导入' : 'RSS 源已导入'), findsOneWidget);
    });
  }
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required _MockGenerator service,
  bool dark = false,
  double textScale = 1,
}) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeBuilderService.buildThemeData(
      dark ? ThemePresets.defaultDark : ThemePresets.defaultLight,
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: AiSourceAnalysisPage(createService: (_) => service),
  ),
);

Finder _field(String key) => find.descendant(
  of: find.byKey(Key(key)),
  matching: find.byType(CupertinoTextField),
);

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _configure(WidgetTester tester) async {
  final field = _field('ai-source-api-key');
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, 'fake-key');
  await _tap(tester, '保存配置');
}

Future<void> _enterWebsite(WidgetTester tester, String url) async {
  final field = _field('ai-source-website');
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.enterText(field, url);
}

class _MockGenerator extends Fake implements MultiAgentSourceService {
  final progress = StreamController<GenerationProgress>.broadcast();
  final result = Completer<SourceGenerationResult>();
  final requests = <(SourceType, String, String?)>[];

  @override
  Stream<GenerationProgress> get progressStream => progress.stream;

  @override
  Future<SourceGenerationResult> generateBookSource({
    required String url,
    String? testKeyword,
    GenerationOptions? options,
  }) {
    requests.add((SourceType.book, url, testKeyword));
    return result.future;
  }

  @override
  Future<SourceGenerationResult> generateRssSource({
    required String url,
    GenerationOptions? options,
  }) {
    requests.add((SourceType.rss, url, null));
    return result.future;
  }

  @override
  void dispose() => progress.close();
}
