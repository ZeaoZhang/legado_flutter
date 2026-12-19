import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('书内搜索缺少书籍时可返回，重新进入后取消选项不改变搜索条件', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('阅读')),
        ...getBookRoutes(),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push(AppRouter.searchContent);
    await tester.pumpAndSettle();
    expect(find.text('缺少内容搜索参数'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    tester
        .element(find.text('阅读'))
        .goToSearchContent(
          book: Book(bookUrl: 'local://sample', name: '样书'),
        );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '月亮');
    await tester.tap(find.byTooltip('搜索选项'));
    await tester.pumpAndSettle();
    final regex = find.widgetWithText(SwitchListTile, '使用正则表达式');
    await tester.tap(regex);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(regex).value, isTrue);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('月亮'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索选项'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(regex).value, isFalse);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(320, 320);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    final clear = find.byTooltip('清空搜索内容');
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text('月亮'), findsNothing);
    expect(find.text('暂无搜索历史'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('阅读'), findsOneWidget);
    RuleJsExecutor.instance.dispose();
  });
}
