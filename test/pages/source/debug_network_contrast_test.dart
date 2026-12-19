import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/debug/debug_models.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/rss/rss_source_edit_screen.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_network_viewer.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:provider/provider.dart';

class _TraceProvider extends Fake
    with ChangeNotifier
    implements BookSourceDebugProvider {
  @override
  final networkTraces = [
    NetworkTrace(
      id: 'trace',
      method: 'GET',
      url: 'https://example.invalid/',
      requestTime: DateTime(2026),
      statusCode: 200,
      requestHeaders: {'Accept': 'text/plain'},
      requestBody: 'abc',
      responseHeaders: {'Content-Type': 'text/html'},
      responseBody: 'defg',
    ),
  ];
}

void main() {
  for (final preset in [ThemePresets.defaultLight, ThemePresets.defaultDark]) {
    final theme = ThemeBuilderService.buildThemeData(preset);
    testWidgets('${preset.name} RSS 过滤说明在页面背景可读', (tester) async {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const RssSourceEditScreen()),
      );
      await tester.tap(find.text('内容过滤'));
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.textContaining('用于过滤广告'));
      expect(
        ReaderChromePalette.contrastRatio(
          text.style!.color!,
          theme.scaffoldBackgroundColor,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });
    testWidgets('${preset.name} 四个调试标签的复制操作可区分且卡片小字可读', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: ChangeNotifierProvider<BookSourceDebugProvider>(
              create: (_) => _TraceProvider(),
              child: const DebugNetworkViewer(),
            ),
          ),
        ),
      );
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      await tester.tap(find.text('GET'));
      await tester.pumpAndSettle();
      for (final (tab, label, value) in [
        ('请求头', '复制请求头：Accept', 'text/plain'),
        ('请求体', '复制请求体', '长度: 3 字符'),
        ('响应头', '复制响应头：Content-Type', 'text/html'),
        ('响应体', '复制响应体', '长度: 4 字符'),
      ]) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        final copy = find.byTooltip(label);
        expect(tester.getSize(copy).shortestSide, greaterThanOrEqualTo(44));
        expect(tester.getSemantics(copy).tooltip, label);
        final color = tab.endsWith('头')
            ? tester
                  .widget<SelectableText>(
                    find.byWidgetPredicate(
                      (w) => w is SelectableText && w.data == value,
                    ),
                  )
                  .style!
                  .color!
            : tester.widget<Text>(find.text(value)).style!.color!;
        expect(
          ReaderChromePalette.contrastRatio(color, theme.cardColor),
          greaterThanOrEqualTo(4.5),
        );
      }
      await tester.tap(find.text('请求列表'));
      await tester.pumpAndSettle();
      expect(find.text('https://example.invalid/'), findsOneWidget);
    });
  }
}
