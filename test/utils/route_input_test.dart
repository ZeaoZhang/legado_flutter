import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/pages/qrcode/qrcode_generator_page.dart';
import 'package:legado_ios/utils/routes/misc_routes.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/utils/routes/settings_routes.dart';

void main() {
  Future<GoRouter> mount(WidgetTester tester, {String initial = '/'}) async {
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('测试首页')),
        ),
        ...[
          ...getMiscRoutes(),
          ...getSettingsRoutes(),
        ].whereType<GoRoute>().where((route) => route.path != '/'),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  for (final (path, message) in [
    (AppRouter.qrcodeGenerator, '缺少有效的二维码内容'),
    (AppRouter.universalLogin, '缺少有效的书源'),
    (AppRouter.exploreSource, '缺少有效的书源'),
    (AppRouter.exploreResult, '缺少有效的书源或发现规则'),
  ]) {
    testWidgets('$path 无参直达时可返回首页', (tester) async {
      await mount(tester, initial: path);
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text('返回首页'));
      await tester.pumpAndSettle();
      expect(find.text('测试首页'), findsOneWidget);
    });
  }

  testWidgets('无效编辑数据不会误进新建表单，且可以返回来源页', (tester) async {
    final router = await mount(tester);
    for (final (path, message) in [
      (AppRouter.dictRuleEdit, '无法读取字典规则'),
      (AppRouter.themeEditor, '无法读取要编辑的主题'),
      (AppRouter.httpTtsEdit, '无法读取朗读引擎配置'),
      (AppRouter.replaceRuleEdit, '无法读取要编辑的替换规则'),
    ]) {
      router.push<void>(path, extra: <String, dynamic>{'id': Object()});
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      await tester.tap(find.text('返回上一页'));
      await tester.pumpAndSettle();
      expect(find.text('测试首页'), findsOneWidget);
    }
  });

  testWidgets('有效二维码仍能显示，错误类型按缺参处理', (tester) async {
    final router = await mount(tester);
    router.push<void>(
      AppRouter.qrcodeGenerator,
      extra: {'content': 'legado', 'title': '测试二维码'},
    );
    await tester.pumpAndSettle();
    expect(find.byType(QRCodeGeneratorPage), findsOneWidget);
    expect(find.text('测试二维码'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    router.push<void>(AppRouter.qrcodeGenerator, extra: {'content': 42});
    await tester.pumpAndSettle();
    expect(find.text('缺少有效的二维码内容'), findsOneWidget);
  });
}
