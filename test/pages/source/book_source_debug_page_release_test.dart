import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/debug/book_source_debug_page.dart';
import 'package:legado_ios/pages/source/debug/widgets/debug_control_panel.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('未配置搜索地址时步骤从运行中转为失败，保留失败说明', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BookSourceDebugPage(
          source: BookSource(
            bookSourceUrl: 'https://example.invalid',
            bookSourceName: '本地调试',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _runDebugInput(tester, 'demo');
    await tester.ensureVisible(find.text('搜索地址未配置'));
    await tester.pumpAndSettle();
    expect(find.text('失败'), findsOneWidget);
    expect(find.text('运行中'), findsNothing);
    expect(find.text('搜索地址为空'), findsOneWidget);
  });
  testWidgets('窄屏大字调试页可滚动到网络面板', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: BookSourceDebugPage(
          source: BookSource(
            bookSourceUrl: 'https://example.invalid',
            bookSourceName: '窄屏调试',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('网络'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('网络'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('暂无网络请求'));
    await tester.pumpAndSettle();
    expect(find.text('暂无网络请求').hitTestable(), findsOneWidget);
  });
  testWidgets('书源调试页可触发搜索、详情、目录、正文四类调试输入', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://debug-release.example',
      bookSourceName: '发布调试源',
      enabled: true,
      searchUrl: 'https://debug-release.example/search,{\$key}',
      ruleSearch: SearchRule(
        bookList: 'body',
        name: 'h1',
        author: '.author',
        bookUrl: 'a@href',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(home: BookSourceDebugPage(source: source)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('书源调试'), findsOneWidget);
    expect(find.text('发布调试源'), findsOneWidget);

    await _runDebugInput(tester, '测试关键词');
    _expectDebugLogForStep(tester, DebugStepType.search);

    await _runDebugInput(tester, 'https://debug-release.example/book/1');
    _expectDebugLogForStep(tester, DebugStepType.bookInfo);

    await _runDebugInput(tester, '++https://debug-release.example/book/1');
    _expectDebugLogForStep(tester, DebugStepType.toc);

    await _runDebugInput(tester, '--https://debug-release.example/chapter/1');
    _expectDebugLogForStep(tester, DebugStepType.content);
  });
}

Future<void> _runDebugInput(WidgetTester tester, String input) async {
  final inputField = find.byKey(const ValueKey('book-source-debug-input'));
  final startButton = find.byKey(
    const ValueKey('book-source-debug-start-button'),
  );

  await tester.enterText(inputField, input);
  await tester.pump();
  await tester.tap(startButton);
  await tester.pumpAndSettle();
}

void _expectDebugLogForStep(WidgetTester tester, DebugStepType stepType) {
  final context = tester.element(find.byType(DebugControlPanel));
  final provider = context.read<BookSourceDebugProvider>();
  expect(
    provider.logs.any((log) => log.stepType == stepType),
    isTrue,
    reason: '应触发 ${stepType.name} 调试路径',
  );
}
