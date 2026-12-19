import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_preview_item.dart';
import 'package:legado_ios/pages/rss/rss_management_screen.dart';
import 'package:legado_ios/pages/rss/widgets/rss_import_preview_dialog.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';

const _url = 'https://example.com/rss_sources.json';
const _progress = '正在下载和解析...';

void main() {
  testWidgets('320 大字下订阅工具可滚动，关闭后保留管理页', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ChangeNotifierProvider<RSSManagementProvider>(
        create: (_) => _HeldPreviewProvider(),
        child: MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const RSSManagementScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
    await tester.pumpAndSettle();
    expect(find.text('订阅工具'), findsOneWidget);
    final scroll = find.ancestor(
      of: find.text('导出 OPML'),
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(scroll, const Offset(0, -650));
    await tester.pumpAndSettle();
    expect(find.text('导出 OPML').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('关闭菜单'));
    await tester.pumpAndSettle();
    expect(find.text('订阅工具'), findsNothing);
    expect(find.text('RSS订阅管理'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final confirm in [true, false]) {
    final action = confirm ? '导入 (1)' : '取消';
    testWidgets('URL import leaves no progress dialog after $action', (
      tester,
    ) async {
      final provider = await _startUrlImport(tester);
      provider.preview.complete([
        RssSourcePreviewItem(
          source: const RssSource(sourceName: 'Fixture', sourceUrl: _url),
          exists: false,
        ),
      ]);
      await tester.pumpAndSettle();

      final preview = find.byType(RssImportPreviewDialog);
      expect(preview, findsOneWidget);
      expect(find.text(_progress, skipOffstage: false), findsNothing);
      await tester.tap(
        find.descendant(of: preview, matching: find.text(action)),
      );
      await tester.pumpAndSettle();

      expect(preview, findsNothing);
      expect(find.text(_progress), findsNothing);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      expect(provider.confirmCalls, confirm ? 1 : 0);
      await _expectMenuAvailable(tester);
    });
  }

  for (final fails in [false, true]) {
    final message = fails ? '解析失败: fixture error' : '没有找到有效的订阅源';
    testWidgets('URL import shows $message without stale progress', (
      tester,
    ) async {
      final provider = await _startUrlImport(tester);
      if (fails) {
        provider.preview.completeError('fixture error');
      } else {
        provider.preview.complete([]);
      }
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.text(_progress, skipOffstage: false), findsNothing);
      expect(find.byType(RssImportPreviewDialog), findsNothing);
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(find.text(_progress), findsNothing);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      await _expectMenuAvailable(tester);
    });
  }
}

Future<_HeldPreviewProvider> _startUrlImport(WidgetTester tester) async {
  final provider = _HeldPreviewProvider();
  await tester.pumpWidget(
    ChangeNotifierProvider<RSSManagementProvider>(
      create: (_) => provider,
      child: const MaterialApp(home: RSSManagementScreen()),
    ),
  );
  await tester.pumpAndSettle();
  await _expectMenuAvailable(tester);
  await tester.tap(find.text('导入订阅'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('输入 URL'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(CupertinoTextField), _url);
  final submit = tester
      .widget<CupertinoDialogAction>(
        find.widgetWithText(CupertinoDialogAction, '下一步'),
      )
      .onPressed!;
  // Simulate a second activation before the URL dialog has rebuilt or closed.
  submit();
  submit();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  expect(provider.requestedUrls, [_url]);
  expect(find.text(_progress), findsOneWidget);
  expect(find.byType(RssImportPreviewDialog), findsNothing);
  expect(
    find.ancestor(
      of: find.text(_progress),
      matching: find.byType(CupertinoAlertDialog),
    ),
    findsNothing,
    reason: 'pending download feedback must not live on a modal route',
  );
  final menuButton = tester.widget<CupertinoButton>(
    find.ancestor(
      of: find.byIcon(CupertinoIcons.ellipsis_circle),
      matching: find.byType(CupertinoButton),
    ),
  );
  expect(menuButton.onPressed, isNull);
  return provider;
}

Future<void> _expectMenuAvailable(WidgetTester tester) async {
  await tester.tap(find.byIcon(CupertinoIcons.ellipsis_circle));
  await tester.pumpAndSettle();
  expect(find.text('导入订阅'), findsOneWidget);
}

class _HeldPreviewProvider extends RSSManagementProvider {
  _HeldPreviewProvider() : super(databaseService: DatabaseService.instance);

  final preview = Completer<List<RssSourcePreviewItem>>();
  final requestedUrls = <String>[];
  int confirmCalls = 0;

  @override
  bool get isLoading => false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<List<RssSourcePreviewItem>> importWithPreview(String input) {
    requestedUrls.add(input);
    return preview.future;
  }

  @override
  Future<RssImportResult> confirmImport(
    List<RssSourcePreviewItem> items,
  ) async {
    confirmCalls++;
    return RssImportResult(success: true, message: 'Imported', successCount: 1);
  }
}
