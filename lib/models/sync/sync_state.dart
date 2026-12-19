import 'package:legado_ios/models/sync/sync_conflict.dart';

/// Sync state types
enum SyncStateType {
  idle,
  syncing,
  success,
  error,
  conflict,
  completed, // Added for compatibility
  failed, // Added for compatibility
}

/// Represents the current state of synchronization
class SyncState {
  final SyncStateType type;
  final String? message;
  final SyncConflict? conflict;
  final double? progress;

  SyncState._(this.type, [this.message, this.conflict, this.progress]);

  factory SyncState.idle() => SyncState._(SyncStateType.idle);

  factory SyncState.syncing(String message, {double? progress}) =>
      SyncState._(SyncStateType.syncing, message, null, progress);

  factory SyncState.success(String message) =>
      SyncState._(SyncStateType.success, message);

  factory SyncState.completed({String? message}) =>
      SyncState._(SyncStateType.completed, message);

  factory SyncState.error(String message) =>
      SyncState._(SyncStateType.error, message);

  factory SyncState.failed(String message) =>
      SyncState._(SyncStateType.failed, message);

  factory SyncState.conflict(SyncConflict conflict) =>
      SyncState._(SyncStateType.conflict, null, conflict);
}
