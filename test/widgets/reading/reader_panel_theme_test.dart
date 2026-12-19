import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/widgets/reader_menu/reader_panel_theme.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

void main() {
  testWidgets('checked popup text and checkmark use the paper foreground', (
    tester,
  ) async {
    final palette = ReaderChromePalette.fromConfig(ReadConfig.darkConfig);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.light().copyWith(
          listTileTheme: const ListTileThemeData(
            textColor: Colors.black,
            iconColor: Colors.black,
            selectedColor: Colors.black,
          ),
        ),
        home: Scaffold(
          body: ReaderPanelTheme(
            palette: palette,
            child: PopupMenuButton<int>(
              itemBuilder: (_) => const [
                CheckedPopupMenuItem<int>(
                  value: 1,
                  checked: true,
                  child: Text('Checked option'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(PopupMenuButton<int>));
    await tester.pumpAndSettle();

    final label = tester.element(find.text('Checked option'));
    final checkmark = tester.element(find.byIcon(Icons.done));
    expect(DefaultTextStyle.of(label).style.color, palette.textColor);
    expect(IconTheme.of(checkmark).color, palette.textColor);
  });
}
