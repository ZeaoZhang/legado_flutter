import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/backup_settings_page.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  late TestEnvironment env;
  late Database db;
  final dbService = DatabaseService.instance;

  setUp(() async {
    env = await TestEnvironment.setup(separateApplicationSupport: true);
    db = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(db);
    await dbService.recreateSchemaForTest(db);
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
    await env.tearDown();
  });

  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    Future<void> Function()? action,
  }) async {
    if (action != null) {
      await tester.runAsync(() async {
        await action();
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
    }
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
    expect(finder, findsWidgets);
  }

  testWidgets('导出数据取消或失败后不再停留在正在导出状态', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    Object? shareResult = '';
    messenger.setMockMethodCallHandler(shareChannel, (_) async {
      if (shareResult is Exception) throw shareResult;
      return shareResult;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));

    await tester.pumpWidget(
      Provider<DatabaseService>.value(
        value: dbService,
        child: const MaterialApp(home: BackupSettingsPage()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('导出数据'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await pumpUntil(
      tester,
      find.text('导出文件已生成，已取消分享'),
      action: () => tester.tap(find.text('导出数据')),
    );
    expect(find.text('正在导出数据...'), findsNothing);
    expect(find.text('导出文件已生成，已取消分享'), findsOneWidget);

    shareResult = PlatformException(code: 'failed');
    await pumpUntil(
      tester,
      find.text('导出文件已生成，但分享失败'),
      action: () => tester.tap(find.text('导出数据')),
    );
    expect(find.text('正在导出数据...'), findsNothing);

    shareResult = 'ok';
    await pumpUntil(
      tester,
      find.text('导出成功'),
      action: () => tester.tap(find.text('导出数据')),
    );
    expect(find.text('导出成功'), findsOneWidget);
  });
}
