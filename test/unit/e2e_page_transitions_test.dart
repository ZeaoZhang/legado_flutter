import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/main.dart';

void main() {
  test('applyE2eThemeOverrides keeps original theme outside E2E mode', () {
    final ThemeData baseTheme = ThemeData.light();

    final ThemeData result = applyE2eThemeOverrides(
      baseTheme,
      isE2eMode: false,
    );

    expect(result.pageTransitionsTheme, same(baseTheme.pageTransitionsTheme));
  });

  test(
    'applyE2eThemeOverrides injects no-animation transitions in E2E mode',
    () {
      final ThemeData baseTheme = ThemeData.light();

      final ThemeData result = applyE2eThemeOverrides(
        baseTheme,
        isE2eMode: true,
      );

      final PageTransitionsBuilder builder =
          result.pageTransitionsTheme.builders[TargetPlatform.macOS]!;

      expect(builder, isA<NoAnimationPageTransitionsBuilder>());
    },
  );

  testWidgets('LegadoWebBootstrapApp renders a deterministic web shell', (
    tester,
  ) async {
    await tester.pumpWidget(const LegadoWebBootstrapApp());

    expect(find.text('Legado Web'), findsOneWidget);
    expect(find.text('Flutter Web 入口已渲染。完整浏览器界面由桌面端本地服务提供。'), findsOneWidget);
    expect(find.text('http://127.0.0.1:1122/vue/'), findsOneWidget);
  });
}
