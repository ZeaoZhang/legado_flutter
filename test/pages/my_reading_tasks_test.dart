import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/my/my_main_page.dart';
import 'package:legado_ios/pages/purchase/reading_presets_page.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'reading tasks precede advanced tools and open the presets page',
    (tester) async {
      const store = MethodChannel('legado/store');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        store,
        (_) async => {'state': 'unavailable'},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(store, null));
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => WebServiceProvider(),
          child: MaterialApp(theme: ThemeData.dark(), home: const MyMainPage()),
        ),
      );
      expect(
        tester.getTopLeft(find.text('全部书签')).dy,
        lessThan(tester.getTopLeft(find.text('AI 书源分析')).dy),
      );
      expect(find.text('备份与恢复'), findsOneWidget);
      final rows = find.byType(IOSListTile);
      final rowHeight = tester.getSize(rows.first).height;
      for (final row in rows.evaluate()) {
        expect(tester.getSize(find.byWidget(row.widget)).height, rowHeight);
      }
      await tester.tap(find.text('阅读排版预设'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ReadingPresetsPage), findsOneWidget);
    },
  );
}
