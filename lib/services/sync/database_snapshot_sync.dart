import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';

/// Transfers only isolated snapshots. SQLite validation and activation stay in
/// BackupService, never in the WebDAV client.
class DatabaseSnapshotSync {
  DatabaseSnapshotSync(this.webDav, this.backup);

  final WebDavService webDav;
  final BackupService backup;

  /// Returns false when the two snapshots are already identical.
  Future<bool> transfer({
    required String remotePath,
    required SyncDirection direction,
    required void Function() checkCancelled,
    required Future<ConflictResolution> Function(SyncConflict) resolve,
  }) async {
    final stage = await Directory.systemTemp.createTemp('legado-webdav-');
    try {
      checkCancelled();
      final local = File('${stage.path}/local.db');
      final incoming = File('${stage.path}/remote.db');
      if (direction != SyncDirection.download) {
        await backup.backupDatabase(local.path);
        checkCancelled();
      }
      if (direction == SyncDirection.upload) {
        await webDav.uploadFile(local, remotePath);
        return true;
      }
      if (direction == SyncDirection.bidirectional &&
          !await webDav.fileExists(remotePath)) {
        if (await webDav.createFileIfAbsent(
          local,
          remotePath,
          checkCancelled: checkCancelled,
        )) {
          return true;
        }
        // 412: the competing snapshot must pass through normal conflict resolution.
      }
      checkCancelled();
      await webDav.downloadFile(remotePath, incoming);
      checkCancelled();
      if (direction == SyncDirection.download) {
        await backup.restoreDatabase(incoming.path);
        return true;
      }
      final localHash = (await sha256.bind(local.openRead()).first).toString();
      final remoteHash = (await sha256.bind(incoming.openRead()).first)
          .toString();
      checkCancelled();
      if (localHash == remoteHash) return false;
      final resolution = await resolve(
        SyncConflict.fromMetadata(
          remotePath: remotePath,
          type: ConflictType.hashMismatch,
          localHash: localHash,
          remoteHash: remoteHash,
          localSize: await local.length(),
          remoteSize: await incoming.length(),
        ),
      );
      checkCancelled();
      switch (resolution) {
        case ConflictResolution.useLocal:
          await webDav.uploadFile(local, remotePath);
        case ConflictResolution.useRemote:
          await backup.restoreDatabase(incoming.path);
        case ConflictResolution.keepBoth:
          await webDav.uploadFile(
            local,
            '$remotePath.conflict-${DateTime.now().microsecondsSinceEpoch}.db',
          );
        case ConflictResolution.askUser:
        case ConflictResolution.useNewer:
        case ConflictResolution.merge:
          throw StateError('数据库快照无法合并或推断新旧，请选择保留本地、远程或两者');
      }
      return true;
    } finally {
      await stage.delete(recursive: true);
    }
  }
}
