import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/debug/debug_models.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_step_timeline.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_variable_inspector.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/ui/widgets/source/source_search_bar.dart';
import 'package:provider/provider.dart';

class _Session extends Fake
    with ChangeNotifier
    implements BookSourceDebugProvider {
  @override
  final variables = {
    'book': {
      'items': [
        {'title': '书名'},
        {'title': '另一本'},
      ],
    },
  };
  @override
  final DebugStep currentStep = DebugStep(
    id: '1',
    stepType: 'search',
    description: '搜索',
    status: 'failed',
    startTime: DateTime(2026),
    endTime: DateTime(2026).add(const Duration(milliseconds: 42)),
    logs: ['解析完成'],
    error: '无匹配',
    data: {'hits': 0, 'url': 'local', 'key': '书', 'page': 1},
  );
  @override
  List<DebugStep> get steps => [currentStep];
}

void main() {
  testWidgets('清空书源搜索不会被未到期的上次输入覆盖', (tester) async {
    final queries = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SourceSearchBar(onSearchChanged: queries.add)),
      ),
    );
    await tester.enterText(find.byType(TextField), '旧查询');
    await tester.pump();
    await tester.tap(find.byTooltip('清空书源搜索'));
    await tester.pump(const Duration(seconds: 1));
    expect(queries, ['']);
    expect(find.byTooltip('清空书源搜索'), findsNothing);
  });
  for (final preset in [ThemePresets.defaultLight, ThemePresets.defaultDark]) {
    final theme = ThemeBuilderService.buildThemeData(preset);
    Future<void> pump(WidgetTester tester, Widget panel) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: ChangeNotifierProvider<BookSourceDebugProvider>(
              create: (_) => _Session(),
              child: panel,
            ),
          ),
        ),
      );
    }

    void contrast(WidgetTester tester, Finder finder) {
      final element = tester.element(finder);
      final w = element.widget;
      final color = w is Text
          ? w.style!.color!
          : (w as SelectableText).style!.color!;
      var background = Colors.transparent;
      element.visitAncestorElements((ancestor) {
        final a = ancestor.widget;
        if (a is DecoratedBox && a.decoration is BoxDecoration) {
          final fill = (a.decoration as BoxDecoration).color;
          if (fill != null) background = Color.alphaBlend(background, fill);
        }
        return background.a < 1;
      });
      expect(background.a, 1);
      expect(
        ReaderChromePalette.contrastRatio(color, background),
        greaterThanOrEqualTo(4.5),
        reason: finder.toString(),
      );
    }

    testWidgets('${preset.name} 变量展开、复制原值和折叠', (tester) async {
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          copied = call.arguments['text'] as String;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await pump(tester, const DebugVariableInspector());
      contrast(tester, find.text('共 1 个变量'));
      contrast(tester, find.text('Map'));
      await tester.tap(find.byTooltip('全部展开'));
      await tester.pumpAndSettle();
      final copy = find.byTooltip('复制变量：book.items[0].title');
      await tester.scrollUntilVisible(
        copy,
        140,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(copy).shortestSide, greaterThanOrEqualTo(44));
      expect(tester.getSemantics(copy).tooltip, '复制变量：book.items[0].title');
      contrast(
        tester,
        find.byWidgetPredicate((w) => w is SelectableText && w.data == '"书名"'),
      );
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(copied, '书名');
      await tester.tap(find.byTooltip('全部折叠'));
      await tester.pumpAndSettle();
      expect(copy, findsNothing);
    });
    testWidgets('${preset.name} 步骤日志、错误及数据预览按合成背景测量', (tester) async {
      await pump(tester, const DebugStepTimeline());
      for (final label in [
        'search',
        '失败',
        '42ms',
        '解析完成',
        '无匹配',
        '数据 (4)',
        'hits:',
        '0',
        '... 还有 1 项',
      ]) {
        final text = find.text(label);
        await tester.ensureVisible(text);
        await tester.pumpAndSettle();
        contrast(tester, text);
      }
    });
  }
}
