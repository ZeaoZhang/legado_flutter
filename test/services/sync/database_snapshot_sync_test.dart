import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/sync/database_snapshot_sync.dart';

import 'memory_webdav_service.dart';

void main() {
  const path = 'backups/library.db';
  test(
    'snapshot upload and remote conflict resolution transfer actual bytes',
    () async {
      final dav = MemoryWebDavService();
      final backup = _Backup();
      final sync = DatabaseSnapshotSync(dav, backup);
      await sync.transfer(
        remotePath: path,
        direction: SyncDirection.upload,
        checkCancelled: () {},
        resolve: (_) async => throw StateError('unexpected conflict'),
      );
      expect(dav.readText(path), 'local snapshot');
      expect(await File(backup.backupPath!).exists(), isFalse);

      dav.writeText(path, 'remote snapshot');
      await sync.transfer(
        remotePath: path,
        direction: SyncDirection.bidirectional,
        checkCancelled: () {},
        resolve: (_) async => ConflictResolution.useRemote,
      );
      expect(backup.restored, 'remote snapshot');
      expect(dav.readText(path), 'remote snapshot');
      expect(await File(backup.restorePath!).exists(), isFalse);
    },
  );

  test('cancel after download does not activate the snapshot', () async {
    final dav = MemoryWebDavService()..writeText(path, 'remote snapshot');
    final backup = _Backup();
    await expectLater(
      DatabaseSnapshotSync(dav, backup).transfer(
        remotePath: path,
        direction: SyncDirection.download,
        checkCancelled: () {
          if (dav.downloadFilePaths.isNotEmpty) throw StateError('cancelled');
        },
        resolve: (_) async => ConflictResolution.useLocal,
      ),
      throwsStateError,
    );
    expect(dav.downloadFilePaths, [path]);
    expect(backup.restored, isNull);
  });
}

class _Backup extends Fake implements BackupService {
  String? backupPath;
  String? restorePath;
  String? restored;

  @override
  Future<String> backupDatabase(String path) async {
    backupPath = path;
    await File(path).writeAsString('local snapshot');
    return path;
  }

  @override
  Future<void> restoreDatabase(String path) async {
    restorePath = path;
    restored = await File(path).readAsString();
  }
}
