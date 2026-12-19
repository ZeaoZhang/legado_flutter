/// Synchronization strategy options
library;

import 'package:legado_ios/models/sync/sync_package.dart';

enum SyncStrategy {
  /// Full sync - upload/download all files
  full,

  /// Incremental sync - only sync changed files
  incremental,

  /// Time-based sync - sync files modified after last sync
  timeBased,

  /// Manual sync - user initiated sync
  manual,

  /// Auto sync - automatic background sync
  auto,
}

/// Conflict resolution strategies
enum ConflictResolution {
  /// Use local version
  useLocal,

  /// Use remote version
  useRemote,

  /// Keep both versions (rename one)
  keepBoth,

  /// Merge changes (for compatible data)
  merge,

  /// Ask user to resolve
  askUser,

  /// Use newer version based on timestamp
  useNewer,
}

/// Sync direction
enum SyncDirection {
  /// Upload to server
  upload,

  /// Download from server
  download,

  /// Bidirectional sync
  bidirectional,
}

extension SyncStrategyExtension on SyncStrategy {
  String get displayName {
    switch (this) {
      case SyncStrategy.full:
        return '完全同步';
      case SyncStrategy.incremental:
        return '增量同步';
      case SyncStrategy.timeBased:
        return '时间增量';
      case SyncStrategy.manual:
        return '手动同步';
      case SyncStrategy.auto:
        return '自动同步';
    }
  }

  String get description {
    switch (this) {
      case SyncStrategy.full:
        return '同步所有文件，无论是否修改';
      case SyncStrategy.incremental:
        return '仅同步已修改的文件';
      case SyncStrategy.timeBased:
        return '同步最后一次同步后修改的文件';
      case SyncStrategy.manual:
        return '手动触发的同步';
      case SyncStrategy.auto:
        return '自动后台同步';
    }
  }
}

extension ConflictResolutionExtension on ConflictResolution {
  String get displayName {
    switch (this) {
      case ConflictResolution.useLocal:
        return '使用本地版本';
      case ConflictResolution.useRemote:
        return '使用远程版本';
      case ConflictResolution.keepBoth:
        return '保留两个版本';
      case ConflictResolution.merge:
        return '合并修改';
      case ConflictResolution.askUser:
        return '询问用户';
      case ConflictResolution.useNewer:
        return '使用最新版本';
    }
  }

  /// Convert ConflictResolution to ConflictAction
  ConflictAction toConflictAction() {
    switch (this) {
      case ConflictResolution.useLocal:
        return ConflictAction.useLocal;
      case ConflictResolution.useRemote:
        return ConflictAction.useRemote;
      case ConflictResolution.merge:
        return ConflictAction.merge;
      case ConflictResolution.keepBoth:
      case ConflictResolution.askUser:
      case ConflictResolution.useNewer:
        return ConflictAction.skip; // Default fallback
    }
  }
}
