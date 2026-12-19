import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_picker_dialog.dart';

void main() {
  for (final (title, min, max, unit) in [
    ('预加载章节数', 1, 20, '章'),
    ('位图缓存大小', 10, 500, 'MB'),
    ('保留图片数量', 0, 1000, '张'),
  ]) {
    for (final compact in [false, true]) {
      testWidgets('$title 紧凑=$compact 边界、键盘、取消与提交', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = compact
            ? const Size(320, 568)
            : const Size(820, 1024);
        tester.platformDispatcher.textScaleFactorTestValue = compact ? 2.5 : 1;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetViewInsets);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        var saved = min;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    final result = await SettingNumberPickerDialog.show(
                      context,
                      title: title,
                      initialValue: saved,
                      minValue: min,
                      maxValue: max,
                      unit: unit,
                      description: '设置$title',
                    );
                    if (result != null) saved = result;
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await tap(find.text('打开'));
        final minus = find.byTooltip('减少$title');
        final plus = find.byTooltip('增加$title');
        final field = find.byType(TextField);
        for (final control in [minus, plus]) {
          expect(
            tester.getSize(control).shortestSide,
            greaterThanOrEqualTo(44),
          );
        }
        expect(
          tester.getCenter(plus).dy > tester.getCenter(field).dy + 20,
          compact,
        );
        IconButton button(String label) => tester.widget<IconButton>(
          find.byWidgetPredicate((w) => w is IconButton && w.tooltip == label),
        );
        expect(button('减少$title').onPressed, isNull);
        await tap(plus);
        expect(find.text('${min + 1}'), findsOneWidget);
        await tester.enterText(field, '$max');
        tester.view.viewInsets = const FakeViewPadding(bottom: 210);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isTrue);
        expect(button('增加$title').onPressed, isNull);
        await tap(minus);
        expect(find.text('${max - 1}'), findsOneWidget);
        for (final invalid in ['', '${max + 1}', '${min - 1}']) {
          await tester.enterText(field, invalid);
          await tester.pumpAndSettle();
          expect(
            tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNull,
          );
        }
        await tester.enterText(field, '$max');
        await tap(find.text('取消'));
        expect(saved, min);
        tester.view.resetViewInsets();
        await tap(find.text('打开'));
        await tester.enterText(field, '$max');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(saved, max);
      });
    }
  }
}
