import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/backup_settings_page.dart';

void main() {
  testWidgets('换机预览明确显示归档内容，并允许取消', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showTransferRestoreConfirmation(
                  context,
                  books: 4,
                  originals: 2,
                  covers: 3,
                  bytes: 1024,
                  missingSourceCount: 1,
                  booksWithMissingSources: 2,
                ),
            child: const Text('预览'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    expect(find.text('换机归档预览'), findsOneWidget);
    expect(find.textContaining('4 本书'), findsOneWidget);
    expect(find.textContaining('2 份原书'), findsOneWidget);
    expect(find.textContaining('3 张封面'), findsOneWidget);
    expect(find.textContaining('缺少 1 个书源'), findsOneWidget);
    expect(find.textContaining('2 本在线书籍'), findsOneWidget);
    expect(find.textContaining('我的 → 书源管理 → … → 导入/导出'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复书库'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
