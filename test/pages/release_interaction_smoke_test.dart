import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/constants/welcome_strings.dart';
import 'package:legado_ios/pages/qrcode/qrcode_generator_page.dart';
import 'package:legado_ios/pages/welcome/welcome_page.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('发布交互冒烟', () {
    testWidgets('窄屏深色首读页显示任务并可跳过', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues(<String, Object>{});

      late GoRouter router;
      router = GoRouter(
        initialLocation: AppRouter.home,
        redirect: (context, state) async {
          final prefs = await SharedPreferences.getInstance();
          final completed = prefs.getBool('onboarding_completed') ?? false;
          if (!completed && state.uri.path != AppRouter.welcome) {
            return AppRouter.welcome;
          }
          if (completed && state.uri.path == AppRouter.welcome) {
            return AppRouter.home;
          }
          return null;
        },
        routes: [
          GoRoute(
            path: AppRouter.home,
            builder: (context, state) => const Scaffold(body: Text('首页')),
          ),
          GoRoute(
            path: AppRouter.welcome,
            builder: (context, state) => const WelcomePage(),
          ),
        ],
      );

      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: ThemeData.dark(), routerConfig: router),
      );
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, AppRouter.welcome);
      expect(find.byType(PageView), findsNothing);
      expect(find.text('试读《把月亮寄到下游》'), findsOneWidget);
      expect(find.text('从文件导入'), findsOneWidget);
      expect(find.text('已有书源'), findsOneWidget);
      expect(find.text('恢复备份'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(WelcomeStrings.skip));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('onboarding_completed'), isTrue);
      expect(router.routeInformationProvider.value.uri.path, AppRouter.home);
      expect(find.text('首页'), findsOneWidget);
    });

    for (final (label, path) in [
      ('已有书源', AppRouter.sourceImportExport),
      ('查找已导入的书源', AppRouter.sourceList),
      ('恢复备份', AppRouter.settingsBackup),
    ]) {
      testWidgets('$label 打开现有页面，返回时进入书架', (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final router = GoRouter(
          initialLocation: AppRouter.welcome,
          redirect: (context, state) async {
            final prefs = await SharedPreferences.getInstance();
            final completed = prefs.getBool('onboarding_completed') ?? false;
            if (!completed && state.uri.path != AppRouter.welcome) {
              return AppRouter.welcome;
            }
            return null;
          },
          routes: [
            GoRoute(
              path: AppRouter.welcome,
              builder: (_, _) => const WelcomePage(),
            ),
            GoRoute(
              path: AppRouter.home,
              builder: (_, _) => const Scaffold(body: Text('书架首页')),
            ),
            GoRoute(
              path: path,
              builder: (context, _) =>
                  Scaffold(appBar: AppBar(title: Text(path))),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        final action = find.text(label);
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.text(path), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('书架首页'), findsOneWidget);
        expect(find.byType(WelcomePage), findsNothing);
      });
    }

    testWidgets('二维码生成页面可显示二维码并调整基础控件', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: QRCodeGeneratorPage(
            content: 'legado://import/rssSource?src=https%3A%2F%2Fexample.com',
            title: '二维码发布测试',
            type: QRCodeType.rssSource,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('二维码发布测试'), findsOneWidget);
      expect(find.text('订阅源'), findsOneWidget);
      expect(find.text('内容预览'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('高容错 (30% 损坏可恢复)'), findsOneWidget);

      await tester.ensureVisible(find.text('M'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('M'));
      await tester.pumpAndSettle();

      expect(find.text('中容错 (15% 损坏可恢复)'), findsOneWidget);

      await tester.ensureVisible(find.byType(Slider));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider), const Offset(-120, 0));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.save_alt), findsWidgets);
      expect(find.byIcon(Icons.share), findsWidgets);
    });
  });
}
