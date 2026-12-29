import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/dict_query_history.dart';
import 'package:legado_ios/pages/dict/dict_query_history_page.dart';
import 'package:legado_ios/providers/dict_provider.dart';
import 'package:provider/provider.dart';

class _History extends DictProvider {
  int loads = 0;
  @override
  Future<void> loadQueryHistory({int? limit}) async {
    loads++;
  }
}

void main() {
  testWidgets('词典空历史不显示无效工具，常用词按次数排序，检索不重复查库', (tester) async {
    final provider = _History();
    addTearDown(provider.dispose);
    Future<void> open() async {
      await tester.pumpWidget(
        ChangeNotifierProvider<DictProvider>.value(
          value: provider,
          child: const MaterialApp(home: DictQueryHistoryPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('暂无查询历史'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('查询历史操作'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    provider.queryHistory.addAll(const [
      DictQueryHistory(word: 'New', queryTime: 2),
      DictQueryHistory(word: 'Older', queryTime: 1, queryCount: 10),
    ]);
    await open();
    double y(String word) => tester.getTopLeft(find.text(word)).dy;
    expect(y('New'), lessThan(y('Older')));
    await tester.tap(find.text('常用词汇'));
    await tester.pumpAndSettle();
    expect(y('New'), greaterThan(y('Older')));
    await tester.enterText(find.byType(TextField), 'old');
    await tester.pumpAndSettle();
    expect(find.text('New'), findsNothing);
    expect(find.text('Older'), findsOneWidget);
    expect(provider.loads, 2);
    expect(tester.takeException(), isNull);
  });
}
