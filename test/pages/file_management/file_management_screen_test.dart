import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/pages/file_management/file_management_screen.dart';
import 'package:legado_ios/services/file/backup_recovery_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../test_utils/test_path_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late File book;
  late BackupRecoveryService backups;
  final platform = PathProviderPlatform.instance;
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('legado-file-screen-');
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: root,
      applicationDocumentsDirectory: root,
    );
    final dir = await FileService().getBooksDirectory();
    book = await File('${dir.path}/sample.txt').writeAsString('book');
    backups = BackupRecoveryService();
    await backups.historyLoaded;
  });
  tearDownAll(() async {
    PathProviderPlatform.instance = platform;
    await root.delete(recursive: true);
  });

  testWidgets('文件管理在窄屏上分别打开离线缓存和书库备份', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const FileManagementScreen()),
        for (final path in [
          AppRouter.settingsStorage,
          AppRouter.settingsBackup,
        ])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(body: Text(path)),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    Future<void> waitForFiles() async {
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byIcon(CupertinoIcons.refresh).evaluate().isNotEmpty) break;
      }
    }

    await waitForFiles();
    expect(find.text('书籍文件'), findsOneWidget);
    expect(find.text('4 B'), findsOneWidget);
    expect(find.text('0 B'), findsNothing);
    for (final (name, path) in [
      ('存储与缓存', AppRouter.settingsStorage),
      ('备份与恢复', AppRouter.settingsBackup),
    ]) {
      await tester.ensureVisible(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text(path), findsOneWidget);
      router.pop();
      await waitForFiles();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('创建增量备份'), findsNothing);
  });

  test('本机备份可恢复缺失的书，增量取最新内容且保留原有文件', () async {
    final full = (await backups.createFullBackup())!;
    final output = Directory('${root.path}/restore');
    final options = RestoreOptions(targetDirectory: output.path);
    final restored = File('${output.path}/books/sample.txt');
    expect(await backups.restoreBackup(full.id, options: options), isTrue);
    expect(await restored.readAsString(), 'book');
    expect(await File('${output.path}/backup_info.json').exists(), isFalse);
    await book.writeAsString('new chapter');
    await book.setLastModified(full.createTime.add(const Duration(seconds: 2)));
    final diff = (await backups.createIncrementalBackup())!;
    await restored.delete();
    expect(await backups.restoreBackup(diff.id, options: options), isTrue);
    expect(await restored.readAsString(), 'new chapter');
    await restored.writeAsString('keep existing');
    expect(await backups.restoreBackup(full.id, options: options), isTrue);
    expect(await restored.readAsString(), 'keep existing');
    await File('${full.path}/books/sample.txt').writeAsString('changed');
    expect(await backups.restoreBackup(full.id, options: options), isFalse);
    expect(await backups.restoreBackup(diff.id, options: options), isFalse);
    expect(await restored.readAsString(), 'keep existing');
  });
}
