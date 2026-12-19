import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/models/sync/sync_method.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_loading_state.dart';
import 'package:legado_ios/pages/book/manga/providers/manga_provider.dart';
import 'package:legado_ios/pages/book/manga/services/manga_image_service.dart';
import 'package:legado_ios/pages/rss/widgets/rss_video_player_option.dart';
import 'package:legado_ios/pages/settings/backup_settings_page.dart';
import 'package:legado_ios/pages/settings/config_qr_scanner_page.dart';
import 'package:legado_ios/pages/settings/webdav_config_page.dart';
import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/state_persistence_service.dart';
import 'package:legado_ios/services/sync/webdav_sync_manager.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:dio/dio.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late TestEnvironment testEnvironment;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testEnvironment = await TestEnvironment.setup();
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    await testEnvironment.tearDown();
  });

  group('发布剩余入口与控件验证', () {
    testWidgets('备份导出和恢复入口可见且按钮回调有效', (tester) async {
      var createCount = 0;
      var restoreFileCount = 0;
      var exportCount = 0;
      var importCount = 0;
      var refreshCount = 0;
      var cleanCount = 0;
      var autoBackupEnabled = true;
      var autoBackupInterval = 24;
      var maxBackupCount = 5;
      Map<String, dynamic>? restoredBackup;
      Map<String, dynamic>? sharedBackup;
      Map<String, dynamic>? deletedBackup;
      final backups = <Map<String, dynamic>>[
        <String, dynamic>{
          'name': 'legado_auto.db',
          'type': 'db',
          'size_mb': 1.2,
          'modified': DateTime(2026, 5, 21, 10, 30).millisecondsSinceEpoch,
          'path': '/tmp/legado_auto.db',
        },
        <String, dynamic>{
          'name': 'legado_export.json',
          'type': 'json',
          'size_mb': 0.8,
          'modified': DateTime(2026, 5, 21, 11, 45).millisecondsSinceEpoch,
          'path': '/tmp/legado_export.json',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              return BackupSettingsView(
                isLoading: false,
                statusMessage: '备份创建成功',
                backupFiles: backups,
                autoBackupEnabled: autoBackupEnabled,
                autoBackupInterval: autoBackupInterval,
                maxBackupCount: maxBackupCount,
                onRefresh: () => refreshCount++,
                onCreateBackup: () => createCount++,
                onRestoreFromFile: () => restoreFileCount++,
                onExportData: () => exportCount++,
                onImportData: () => importCount++,
                onAutoBackupEnabledChanged: (value) {
                  setState(() => autoBackupEnabled = value);
                },
                onAutoBackupIntervalChanged: (value) {
                  setState(() => autoBackupInterval = value);
                },
                onMaxBackupCountChanged: (value) {
                  setState(() => maxBackupCount = value);
                },
                onRestoreBackup: (backup) => restoredBackup = backup,
                onShareBackup: (backup) => sharedBackup = backup,
                onDeleteBackup: (backup) => deletedBackup = backup,
                onCleanOldBackups: () => cleanCount++,
              );
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('备份与恢复'), findsOneWidget);
      expect(find.text('备份创建成功'), findsOneWidget);
      expect(find.text('立即备份'), findsOneWidget);
      expect(find.textContaining('不含本地书籍文件'), findsOneWidget);
      expect(find.text('从文件恢复'), findsOneWidget);
      expect(find.text('导出数据'), findsOneWidget);
      expect(find.text('导入数据'), findsOneWidget);
      expect(find.text('启用自动备份'), findsOneWidget);
      expect(find.text('备份间隔'), findsOneWidget);
      expect(find.text('保留备份数量'), findsOneWidget);
      expect(find.text('legado_auto.db'), findsOneWidget);
      expect(find.text('legado_export.json'), findsOneWidget);
      expect(find.text('清理旧备份'), findsOneWidget);

      await tester.tap(find.byIcon(CupertinoIcons.refresh));
      await tester.pump();
      await tester.tap(find.text('立即备份'));
      await tester.pump();
      await tester.tap(find.text('从文件恢复'));
      await tester.pump();
      await tester.tap(find.text('导出数据'));
      await tester.pump();
      await tester.tap(find.text('导入数据'));
      await tester.pump();
      await tester.ensureVisible(find.text('清理旧备份'));
      await tester.pump();
      await tester.tap(find.text('清理旧备份'));
      await tester.pump();

      expect(refreshCount, 1);
      expect(createCount, 1);
      expect(restoreFileCount, 1);
      expect(exportCount, 1);
      expect(importCount, 1);
      expect(cleanCount, 1);

      await tester.ensureVisible(find.text('启用自动备份'));
      await tester.pump();
      await tester.tap(find.text('启用自动备份'));
      await tester.pump();
      expect(autoBackupEnabled, isFalse);
      expect(find.text('备份间隔'), findsNothing);
      expect(find.text('保留备份数量'), findsNothing);

      await tester.tap(find.text('启用自动备份'));
      await tester.pump();
      expect(autoBackupEnabled, isTrue);
      await tester.ensureVisible(find.text('备份间隔'));
      await tester.pump();
      await tester.tap(find.text('备份间隔'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('12 小时'));
      await tester.pumpAndSettle();
      expect(autoBackupInterval, 12);

      await tester.ensureVisible(find.text('保留备份数量'));
      await tester.pump();
      await tester.tap(find.text('保留备份数量'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('10 个'));
      await tester.pumpAndSettle();
      expect(maxBackupCount, 10);

      await tester.ensureVisible(find.text('legado_auto.db'));
      await tester.pump();
      await tester.tap(find.text('legado_auto.db'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复此备份'));
      await tester.pumpAndSettle();
      expect(restoredBackup?['name'], 'legado_auto.db');

      await tester.ensureVisible(find.text('legado_export.json'));
      await tester.pump();
      await tester.tap(find.text('legado_export.json'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('分享备份文件'));
      await tester.pumpAndSettle();
      expect(sharedBackup?['name'], 'legado_export.json');

      await tester.ensureVisible(find.text('legado_export.json'));
      await tester.pump();
      await tester.tap(find.text('legado_export.json'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除此备份'));
      await tester.pumpAndSettle();
      expect(deletedBackup?['name'], 'legado_export.json');
    });

    test('自动备份配置保存后可重新读取', () async {
      final configRepo = ConfigRepository(databaseService: dbService);

      await configRepo.setAutoBackup(true);
      await configRepo.setInt('auto_backup_interval', 12);
      await configRepo.setInt('max_backup_count', 10);

      expect(await configRepo.isAutoBackupEnabled(), isTrue);
      expect(await configRepo.getIntOrDefault('auto_backup_interval', 24), 12);
      expect(await configRepo.getIntOrDefault('max_backup_count', 5), 10);
    });

    testWidgets('WebDAV 设置表单校验和同步配置保存有效', (tester) async {
      final syncManager = _FakeWebDavSyncManager();
      final provider = SyncProvider(
        webDavSyncManager: syncManager,
        persistenceService: StatePersistenceService.instance,
      );
      await provider.initialize();

      await provider.setSyncMethod(SyncMethod.webdav);
      await provider.setAutoSyncEnabled(true);
      await provider.setAutoSyncInterval(45);
      await provider.setSyncOnlyOnWifi(false);
      await provider.setDefaultConflictResolution(ConflictResolution.useRemote);

      final reloaded = SyncProvider(
        webDavSyncManager: _FakeWebDavSyncManager(),
        persistenceService: StatePersistenceService.instance,
      );
      await reloaded.initialize();

      expect(reloaded.syncMethod, SyncMethod.webdav);
      expect(reloaded.autoSyncEnabled, isTrue);
      expect(reloaded.autoSyncInterval, 45);
      expect(reloaded.syncOnlyOnWifi, isFalse);
      expect(reloaded.defaultConflictResolution, ConflictResolution.useRemote);

      await tester.pumpWidget(
        ChangeNotifierProvider<SyncProvider>.value(
          value: provider,
          child: const MaterialApp(home: WebDavConfigPage()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byTooltip('保存'));
      await tester.pumpAndSettle();
      expect(find.text('请输入服务器地址'), findsOneWidget);
      expect(find.text('请输入用户名'), findsOneWidget);
      expect(find.text('请输入密码'), findsOneWidget);

      provider.dispose();
      reloaded.dispose();
    });

    testWidgets('配置二维码扫描页有权限和相机错误提示', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: buildConfigQrScannerErrorView(
                context,
                const MobileScannerException(
                  errorCode: MobileScannerErrorCode.permissionDenied,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('相机不可用'), findsOneWidget);
      expect(find.text('请授予相机权限后重试'), findsOneWidget);
    });

    test('漫画图片解析和章节切换有效', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'manga_preload_count': 0,
      });
      final provider = MangaProvider(
        imageService: MangaImageService(dio: Dio()),
      );

      await provider.initialize(
        bookUrl: 'https://manga.example/book',
        bookName: '发布漫画',
        totalChapterCount: 2,
        initialChapterIndex: 0,
        initialPageIndex: 0,
      );
      expect(provider.loadingInfo.state, MangaLoadingState.loading);

      await provider.loadChapter(
        0,
        chapterName: '第一话',
        content:
            '<img src="https://img.example.com/1.jpg">'
            '<img src="/2.jpg">',
      );

      expect(provider.loadingInfo.state, MangaLoadingState.success);
      expect(provider.currentChapterImageCount, 2);
      expect(provider.allPages.first.imageUrl, 'https://img.example.com/1.jpg');

      await provider.nextPage();
      expect(provider.currentPageIndex, 1);

      await provider.loadChapter(
        1,
        chapterName: '第二话',
        content: 'https://img.example.com/3.webp',
      );
      await provider.jumpTo(chapterIndex: 1);

      expect(provider.currentChapterIndex, 1);
      expect(provider.currentChapterImageCount, 1);

      await provider.previousPage();
      expect(provider.currentChapterIndex, 0);
      expect(provider.currentPageIndex, 1);

      await provider.loadChapter(
        3,
        chapterName: '空章节',
        content: '<p>no image</p>',
      );
      expect(provider.loadingInfo.state, MangaLoadingState.error);
      expect(provider.loadingInfo.message, '章节无图片内容');

      provider.dispose();
    });

    testWidgets('RSS 平台嵌入只有明确的前往平台入口，不启动原生或网页内播', (tester) async {
      Uri? opened;
      var webTapped = false;
      var nativeTapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RssVideoPlayerOption(
              htmlContent:
                  '<iframe src="https://www.youtube.com/embed/demo"></iframe>',
              onPlayNative: () => nativeTapped = true,
              onPlayInWebView: () => webTapped = true,
              onOpenMediaPage: (uri) => opened = uri,
            ),
          ),
        ),
      );

      expect(opened, isNull);
      expect(find.text('应用内播放'), findsNothing);
      await tester.tap(find.text('前往 YouTube'));
      expect(opened, Uri.parse('https://www.youtube.com/embed/demo'));
      expect(webTapped, isFalse);
      expect(nativeTapped, isFalse);
    });
  });
}

class _FakeWebDavSyncManager extends WebDavSyncManager {
  _FakeWebDavSyncManager() : super(webDavService: WebDavService());

  @override
  Stream<SyncState> get syncStateStream => const Stream<SyncState>.empty();

  @override
  Future<void> init() async {}

  @override
  Future<bool> testConnection() async => true;

  @override
  List<SyncLogEntry> getRecentLogs({int limit = 20}) => const <SyncLogEntry>[];

  @override
  List<SyncConflict> getPendingConflicts() => const <SyncConflict>[];

  @override
  Future<void> setAutoSyncEnabled(bool enabled) async {}

  @override
  Future<void> setAutoSyncInterval(int minutes) async {}

  @override
  Future<void> setSyncOnlyOnWifi(bool enabled) async {}

  @override
  Future<void> setDefaultConflictResolution(
    ConflictResolution resolution,
  ) async {}

  @override
  void cancelSync() {}

  @override
  Future<void> clearCache() async {}

  @override
  Future<void> clearLogs({int? daysToKeep}) async {}
}
