import 'dart:async';

import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/utils/logger.dart';

/// Service for detecting and resolving synchronization conflicts
class ConflictResolutionService {
  // Stream controller for conflict events
  final _conflictController = StreamController<SyncConflict>.broadcast();

  // Pending conflicts awaiting user resolution
  final List<SyncConflict> _pendingConflicts = [];

  // Resolution callbacks
  final Map<String, Completer<ConflictResolution>> _resolutionCompleters = {};

  /// Stream of conflicts
  Stream<SyncConflict> get conflictStream => _conflictController.stream;

  /// Get all pending conflicts
  List<SyncConflict> get pendingConflicts =>
      List.unmodifiable(_pendingConflicts);

  /// Detect conflict between local and remote versions
  SyncConflict? detectConflict({
    required String remotePath,
    String? localPath,
    String? localHash,
    String? remoteHash,
    DateTime? localModified,
    DateTime? remoteModified,
    int? localSize,
    int? remoteSize,
    bool localExists = true,
    bool remoteExists = true,
  }) {
    ConflictType? conflictType;

    if (!localExists && remoteExists) {
      // File deleted locally but exists remotely
      conflictType = ConflictType.deletedLocal;
    } else if (localExists && !remoteExists) {
      // File deleted remotely but exists locally
      conflictType = ConflictType.deletedRemote;
    } else if (localExists && remoteExists) {
      // Both exist, check for modifications
      if (localHash != null && remoteHash != null && localHash != remoteHash) {
        conflictType = ConflictType.modifiedBoth;
      }
    }

    if (conflictType != null) {
      final conflict = SyncConflict.fromMetadata(
        remotePath: remotePath,
        localPath: localPath,
        type: conflictType,
        localHash: localHash,
        remoteHash: remoteHash,
        localModified: localModified,
        remoteModified: remoteModified,
        localSize: localSize,
        remoteSize: remoteSize,
      );

      _pendingConflicts.add(conflict);
      _conflictController.add(conflict);

      return conflict;
    }

    return null;
  }

  /// Resolve a conflict
  Future<ConflictResolution> resolveConflict(
    SyncConflict conflict,
    ConflictResolution defaultResolution,
  ) async {
    ConflictResolution resolution;

    switch (defaultResolution) {
      case ConflictResolution.askUser:
        // Wait for user to resolve
        resolution = await _waitForUserResolution(conflict);
        break;

      case ConflictResolution.useNewer:
        // Automatically use newer version based on timestamp
        resolution = _resolveByTimestamp(conflict);
        break;

      case ConflictResolution.useLocal:
      case ConflictResolution.useRemote:
      case ConflictResolution.keepBoth:
      case ConflictResolution.merge:
        // Use specified strategy
        resolution = defaultResolution;
        break;
    }

    // Remove from pending
    _pendingConflicts.removeWhere((c) => c.id == conflict.id);

    AppLogger.instance.info(
      'Conflict resolved: ${conflict.remotePath} with ${resolution.displayName}',
    );

    return resolution;
  }

  /// Resolve conflict based on timestamp (use newer version)
  ConflictResolution _resolveByTimestamp(SyncConflict conflict) {
    if (conflict.localModified == null && conflict.remoteModified == null) {
      return ConflictResolution.useLocal;
    }

    if (conflict.localModified == null) {
      return ConflictResolution.useRemote;
    }

    if (conflict.remoteModified == null) {
      return ConflictResolution.useLocal;
    }

    return conflict.localModified!.isAfter(conflict.remoteModified!)
        ? ConflictResolution.useLocal
        : ConflictResolution.useRemote;
  }

  /// Wait for user to resolve conflict
  Future<ConflictResolution> _waitForUserResolution(
    SyncConflict conflict,
  ) async {
    final completer = Completer<ConflictResolution>();
    _resolutionCompleters[conflict.id] = completer;
    if (!_pendingConflicts.any((item) => item.id == conflict.id)) {
      _pendingConflicts.add(conflict);
    }

    // Emit conflict event for UI to handle
    _conflictController.add(conflict);

    // Wait for resolution with timeout
    try {
      final resolution = await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          // Default to keeping both versions if user doesn't respond
          return ConflictResolution.keepBoth;
        },
      );
      return resolution;
    } finally {
      _resolutionCompleters.remove(conflict.id);
    }
  }

  /// Provide user resolution for a conflict
  void provideResolution(String conflictId, ConflictResolution resolution) {
    final completer = _resolutionCompleters[conflictId];
    if (completer != null && !completer.isCompleted) {
      completer.complete(resolution);
    }
  }

  /// Get pending conflicts (method alias for compatibility)
  List<SyncConflict> getPendingConflicts() {
    return pendingConflicts;
  }

  /// Resolve all pending conflicts with a strategy
  Future<void> resolveAllPending(ConflictResolution resolution) async {
    final conflicts = List<SyncConflict>.from(_pendingConflicts);
    for (final conflict in conflicts) {
      await resolveConflict(conflict, resolution);
    }
  }

  /// Clear all pending conflicts
  void clearPendingConflicts() {
    _pendingConflicts.clear();
    // Cancel all pending resolutions
    for (final completer in _resolutionCompleters.values) {
      if (!completer.isCompleted) {
        completer.complete(ConflictResolution.keepBoth);
      }
    }
    _resolutionCompleters.clear();
  }

  /// Get conflict by ID
  SyncConflict? getConflictById(String conflictId) {
    try {
      return _pendingConflicts.firstWhere((c) => c.id == conflictId);
    } catch (e) {
      return null;
    }
  }

  /// Check if there are pending conflicts
  bool get hasPendingConflicts => _pendingConflicts.isNotEmpty;

  /// Get number of pending conflicts
  int get pendingConflictCount => _pendingConflicts.length;

  /// Dispose resources
  void dispose() {
    _conflictController.close();
    clearPendingConflicts();
  }
}
