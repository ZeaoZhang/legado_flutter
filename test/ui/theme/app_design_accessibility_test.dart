import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';

Widget _shell(Widget child) => MaterialApp(
  theme: ThemeData.dark(),
  builder: (context, content) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: const TextScaler.linear(2)),
    child: content!,
  ),
  home: Scaffold(body: child),
);

void main() {
  testWidgets('short dark recovery state scrolls to a complete action', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 220));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var retries = 0;
    await tester.pumpWidget(
      _shell(
        AppStatusPanel(
          icon: CupertinoIcons.exclamationmark_circle,
          title: '无法加载当前书源',
          message: '请检查网络连接。你的阅读进度不会受影响。',
          children: [
            FilledButton(onPressed: () => retries++, child: const Text('重试')),
          ],
        ),
      ),
    );
    final retry = find.text('重试');
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a settings row exposes one labeled toggle at double text', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    await tester.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var value = false;
    var changes = 0;
    const title = '在阅读器显示章节位置';
    await tester.pumpWidget(
      _shell(
        StatefulBuilder(
          builder: (_, setState) => SettingSwitch(
            title: title,
            subtitle: '章节位置会显示在页脚',
            value: value,
            onChanged: (next) {
              changes++;
              setState(() => value = next);
            },
          ),
        ),
      ),
    );
    final button = find.bySemanticsLabel(RegExp(title));
    expect(button, findsOneWidget);
    final node = tester.getSemantics(button);
    expect(node.flagsCollection.isToggled, Tristate.isFalse);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(changes, 1);
    expect(
      tester.getSemantics(button).flagsCollection.isToggled,
      Tristate.isTrue,
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('long settings choices open and select at double text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    int? chosen;
    await tester.pumpWidget(
      _shell(
        SettingDropdown<int>(
          title: '打开连载后选择章节的方式',
          value: 1,
          items: const [
            DropdownMenuItem(value: 1, child: Text('从上次阅读的位置继续')),
            DropdownMenuItem(value: 2, child: Text('直接查看章节目录')),
          ],
          onChanged: (value) => chosen = value,
        ),
      ),
    );
    await tester.tap(find.text('打开连载后选择章节的方式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('直接查看章节目录'));
    await tester.pumpAndSettle();
    expect(chosen, 2);
    expect(tester.takeException(), isNull);
  });
}
