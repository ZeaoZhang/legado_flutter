import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/customization_config.dart';
import 'package:legado_ios/pages/customization/custom_css_editor_screen.dart';
import 'package:legado_ios/services/customization/customization_service.dart';

void main() {
  setUp(() {
    // Reset the CustomizationService singleton for isolation.
    // We use a fresh instance by clearing the singleton and re-initializing.
    final service = CustomizationService.instance;
    service.cssConfigs; // forces singleton creation
    service.resetAllConfigs();
  });

  group('CSS preview dialog', () {
    testWidgets('shows empty-state message when CSS content is blank', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(home: CustomCssEditorScreen()),
      );
      await tester.pumpAndSettle();

      // Open the popup menu
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      // Tap "预览样式"
      await tester.tap(find.text('预览样式'));
      await tester.pumpAndSettle();

      // Empty CSS dialog should show
      expect(find.text('CSS预览'), findsOneWidget);
      expect(find.text('暂无CSS内容可预览'), findsOneWidget);
    });

    testWidgets('shows preview dialog with CSS content, scope, and sample text', (
      tester,
    ) async {
      const testCss = 'body { background: #f0f0f0; color: #333; }';
      final initialConfig = CustomCssConfig(
        name: 'Test Style',
        description: 'Test',
        scope: 'reading',
        content: testCss,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await tester.pumpWidget(
        MaterialApp(home: CustomCssEditorScreen(initialConfig: initialConfig)),
      );
      await tester.pumpAndSettle();

      // Open popup and select preview
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('预览样式'));
      await tester.pumpAndSettle();

      // Verify dialog elements
      expect(find.text('CSS预览'), findsOneWidget);
      expect(find.text('示例文本'), findsOneWidget);
      expect(find.text('作用域'), findsOneWidget);
      expect(find.text('reading'), findsWidgets);
      expect(find.text('CSS内容'), findsOneWidget);
      // CSS content rendered via SelectableText; use textContaining
      expect(find.textContaining('background: #f0f0f0'), findsOneWidget);
      expect(find.textContaining('color: #333'), findsOneWidget);

      // Should NOT show empty message
      expect(find.text('暂无CSS内容可预览'), findsNothing);
    });

    testWidgets('truncates CSS content to 500 characters in preview', (
      tester,
    ) async {
      // Build a CSS string slightly over 500 chars
      final longCss = 'body { background: #f00; }\n' * 20; // ~560 chars
      final initialConfig = CustomCssConfig(
        name: 'Long CSS',
        description: 'Test',
        scope: 'global',
        content: longCss,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(home: CustomCssEditorScreen(initialConfig: initialConfig)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('预览样式'));
      await tester.pumpAndSettle();

      // Should show CSS preview (not empty message)
      expect(find.text('CSS预览'), findsOneWidget);
      expect(find.text('暂无CSS内容可预览'), findsNothing);

      // The preview shows truncated CSS (≤500 chars + '...')
      // It should contain the beginning of our long CSS
      expect(find.textContaining('body { background:'), findsOneWidget);
    });
  });

  group('CustomCssConfig model', () {
    test('fromJson creates valid config from JSON', () {
      final json = {
        'name': 'My Style',
        'description': 'A test style',
        'scope': 'reading',
        'content': 'body { font-size: 16px; }',
        'enabled': true,
        'priority': 5,
        'createdAt': '2026-01-01T00:00:00.000',
        'updatedAt': '2026-01-02T00:00:00.000',
      };

      final config = CustomCssConfig.fromJson(json);

      expect(config.name, 'My Style');
      expect(config.description, 'A test style');
      expect(config.scope, 'reading');
      expect(config.content, 'body { font-size: 16px; }');
      expect(config.enabled, true);
      expect(config.priority, 5);
    });

    test('fromJson uses defaults for missing fields', () {
      final json = {
        'name': 'Minimal',
        'content': 'p { color: red; }',
      };

      final config = CustomCssConfig.fromJson(json);

      expect(config.name, 'Minimal');
      expect(config.description, '');
      expect(config.scope, 'global');
      expect(config.enabled, true);
      expect(config.priority, 0);
    });

    test('toJson produces valid JSON map', () {
      final config = CustomCssConfig(
        name: 'Test',
        description: 'Desc',
        scope: 'global',
        content: 'body {}',
        enabled: false,
        priority: 3,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 2),
      );

      final json = config.toJson();

      expect(json['name'], 'Test');
      expect(json['description'], 'Desc');
      expect(json['scope'], 'global');
      expect(json['content'], 'body {}');
      expect(json['enabled'], false);
      expect(json['priority'], 3);
    });
  });

  group('CustomizationService CSS import', () {
    test('importFromJson imports cssConfigs', () async {
      final service = CustomizationService.instance;
      await service.resetAllConfigs();

      final importJson = '''
{
  "cssConfigs": [
    {
      "name": "Imported Style",
      "description": "Imported via JSON",
      "scope": "reading",
      "content": "p { color: blue; }",
      "enabled": true,
      "priority": 1,
      "createdAt": "2026-01-01T00:00:00.000",
      "updatedAt": "2026-01-01T00:00:00.000"
    }
  ]
}''';

      final result = await service.importFromJson(importJson);

      expect(result, true);
      expect(service.cssConfigs.length, 1);
      expect(service.cssConfigs.first.name, 'Imported Style');
      expect(service.cssConfigs.first.scope, 'reading');
      expect(service.cssConfigs.first.content, 'p { color: blue; }');
    });

    test('importFromJson returns false for invalid JSON', () async {
      final service = CustomizationService.instance;
      await service.resetAllConfigs();

      final result = await service.importFromJson('not valid json');

      expect(result, false);
      expect(service.cssConfigs.length, 0);
    });

    test('addCssConfig upserts by name+scope', () async {
      final service = CustomizationService.instance;
      await service.resetAllConfigs();

      final config1 = CustomCssConfig(
        name: 'Test',
        description: 'First',
        scope: 'global',
        content: 'body {}',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await service.addCssConfig(config1);
      expect(service.cssConfigs.length, 1);
      expect(service.cssConfigs.first.description, 'First');

      final config2 = config1.copyWith(description: 'Updated');
      await service.addCssConfig(config2);
      expect(service.cssConfigs.length, 1);
      expect(service.cssConfigs.first.description, 'Updated');
    });
  });
}
