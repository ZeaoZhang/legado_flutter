import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/services/sync/incremental_sync_service.dart';
import 'package:legado_ios/services/sync/webdav_sync_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'memory_webdav_service.dart';

void main() {
  group('WebDavSyncManager', () {
    late MemoryWebDavService webDav;
    late WebDavSyncManager manager;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      webDav = MemoryWebDavService();
      manager = WebDavSyncManager(
        webDavService: webDav,
        incrementalSync: IncrementalSyncService(webDavService: webDav),
      );
    });

    tearDown(() {
      manager.dispose();
    });

    test('init loads collaborators and persists auto sync settings', () async {
      await manager.init();

      expect(webDav.initCount, 1);
      expect(manager.isAutoSyncEnabled, isFalse);
      expect(manager.autoSyncInterval, 30);
      expect(manager.syncOnlyOnWifi, isTrue);

      await manager.setAutoSyncInterval(45);
      await manager.setSyncOnlyOnWifi(false);
      await manager.setAutoSyncEnabled(true);

      expect(manager.autoSyncInterval, 45);
      expect(manager.syncOnlyOnWifi, isFalse);
      expect(manager.isAutoSyncEnabled, isTrue);

      await manager.setAutoSyncEnabled(false);
      expect(manager.isAutoSyncEnabled, isFalse);
    });

    test('manual sync distinguishes a saved offline account', () async {
      final offline = _OfflineWebDav();
      final recovering = WebDavSyncManager(webDavService: offline);
      addTearDown(recovering.dispose);
      await recovering.init();

      final result = await recovering.performManualSync(
        localFile: File('unused-while-offline'),
        remotePath: 'sync/book.txt',
      );

      expect(result.success, isFalse);
      expect(result.error, contains('暂不可用'));
      expect(offline.initCount, 2);
      expect(offline.uploadFilePaths, isEmpty);
    });

    test('file APIs delegate to injected WebDAV service', () async {
      await manager.init();
      final tempDir = await Directory.systemTemp.createTemp(
        'webdav_sync_manager_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final localFile = File('${tempDir.path}/local.txt');
      await localFile.writeAsString('local data');

      await manager.uploadFile(localFile, 'sync/local.txt');
      expect(webDav.uploadFilePaths, contains('sync/local.txt'));

      final downloaded = await manager.downloadFile(
        'sync/local.txt',
        '${tempDir.path}/downloaded.txt',
      );
      expect(downloaded, isNotNull);
      expect(await downloaded!.readAsString(), 'local data');
      expect(webDav.downloadFilePaths, contains('sync/local.txt'));

      final files = await manager.listFiles('sync');
      expect(files, contains('sync/local.txt'));
    });

    test(
      'automatic entry point delegates without resetting visible state',
      () async {
        await manager.init();
        final states = <SyncState>[];
        final subscription = manager.syncStateStream.listen(states.add);
        addTearDown(subscription.cancel);
        var calls = 0;
        manager.autoSyncRunner = () async {
          calls++;
        };

        await manager.performAutoSync();
        await Future<void>.delayed(Duration.zero);

        expect(calls, 1);
        expect(states, isEmpty);
      },
    );

    test(
      'incremental first upload resolves a lost create race instead of replacing the winner',
      () async {
        final dir = await Directory.systemTemp.createTemp('incremental-race-');
        addTearDown(() => dir.delete(recursive: true));
        final local = await File('${dir.path}/file').writeAsString('local');
        final remote = _LostRace();
        final sync = IncrementalSyncService(webDavService: remote);
        await sync.init();
        final result = await sync.performIncrementalSync(
          remotePath: 'file',
          localFile: local,
          defaultResolution: ConflictResolution.useRemote,
        );
        expect(result.success, isTrue);
        expect(remote.uploadFilePaths, isEmpty);
        expect(await local.readAsString(), 'winner');
      },
    );

    test('testConnection uses injected WebDAV result', () async {
      await manager.init();

      webDav.testConnectionResult = false;
      expect(await manager.testConnection(), isFalse);

      webDav.testConnectionResult = true;
      expect(await manager.testConnection(), isTrue);
    });
  });
}

class _LostRace extends MemoryWebDavService {
  @override
  Future<bool> fileExists(String remotePath) async {
    writeText(remotePath, 'winner');
    return false;
  }
}

class _OfflineWebDav extends MemoryWebDavService {
  _OfflineWebDav() : super(configured: false);

  @override
  bool get hasSavedAccount => true;
}
