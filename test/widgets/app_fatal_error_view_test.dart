import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/widgets/app_fatal_error_view.dart';

void main() {
  testWidgets(
    'recovery remains reachable below a long diagnostic on a small dark screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: AppFatalErrorView(
              details: FlutterErrorDetails(
                exception: StateError(List.filled(35, '诊断信息').join('\n')),
              ),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('重启应用'));
      await tester.pumpAndSettle();
      expect(find.text('重启应用').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
