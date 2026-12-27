import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/backup_settings_page.dart';

void main() {
  for (final full in [false, true]) {
    final version = full ? '整机' : '旧版';
    testWidgets('$version归档预览明确显示归档内容，并允许取消', (tester) async {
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
                    missingSourceCount: full ? 0 : 1,
                    booksWithMissingSources: full ? 0 : 2,
                    includesSettings: full,
                    bookSources: full ? 5 : 0,
                    rssSources: full ? 6 : 0,
                  ),
              child: const Text('预览'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      expect(find.text(full ? '数据导入预览' : '换机归档预览'), findsOneWidget);
      expect(find.textContaining('4 本书'), findsOneWidget);
      expect(find.textContaining('2 份原书'), findsOneWidget);
      expect(find.textContaining('3 张封面'), findsOneWidget);
      expect(find.textContaining('不含登录凭据'), findsOneWidget);
      if (full) {
        expect(find.textContaining('5 个书源 · 6 个订阅源'), findsOneWidget);
        expect(find.textContaining('来源规则可能执行脚本'), findsOneWidget);
        expect(find.textContaining('替换本机书库'), findsOneWidget);
        expect(find.textContaining('同地址保留本机来源'), findsOneWidget);
        expect(find.textContaining('恢复应用偏好和排版预设'), findsOneWidget);
        expect(find.textContaining('旧版归档不包含书源规则'), findsNothing);
      } else {
        expect(find.textContaining('保留本机配置及来源'), findsOneWidget);
        expect(find.textContaining('缺少 1 个书源'), findsOneWidget);
        expect(find.textContaining('2 本在线书籍'), findsOneWidget);
        expect(find.textContaining('我的 → 书源管理 → … → 导入/导出'), findsOneWidget);
      }
      expect(result, isNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(full ? '确认导入' : '恢复书库'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  }
}
