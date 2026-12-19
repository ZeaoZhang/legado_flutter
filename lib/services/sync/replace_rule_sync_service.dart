import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/sync/replace_rule_sync.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Replace rule synchronization service
/// Handles sync of replace rules with WebDAV
class ReplaceRuleSyncService {
  final ReplaceRuleRepository _replaceRuleRepository;
  final WebDavService _webDavService;

  static const String _syncPath = 'sources/replace_rules.json';
  static const String _backupPath = 'backup/replace_rules';

  ReplaceRuleSyncService({
    ReplaceRuleRepository? repository,
    WebDavService? webDavService,
  }) : _replaceRuleRepository = repository ?? ReplaceRuleRepository.instance,
       _webDavService = webDavService ?? WebDavService();

  /// Export replace rules to JSON bytes
  Future<Uint8List> exportReplaceRules({
    List<ReplaceRule>? rules,
    String? deviceId,
    String? deviceName,
  }) async {
    try {
      rules ??= await _replaceRuleRepository.getAllRules();

      final sync = ReplaceRuleSync.create(
        replaceRules: rules,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      final jsonString = jsonEncode(sync.toJson());
      return Uint8List.fromList(utf8.encode(jsonString));
    } catch (e) {
      AppLogger.instance.error('Failed to export replace rules: $e');
      rethrow;
    }
  }

  /// Import replace rules from JSON bytes
  Future<ReplaceRuleSync> importReplaceRules(Uint8List data) async {
    try {
      final jsonString = utf8.decode(data);
      final jsonData = jsonDecode(jsonString) as Map<String, dynamic>;
      return ReplaceRuleSync.fromJson(jsonData);
    } catch (e) {
      AppLogger.instance.error('Failed to import replace rules: $e');
      rethrow;
    }
  }

  /// Upload replace rules to WebDAV
  Future<void> uploadToWebDav({
    List<ReplaceRule>? rules,
    String? deviceId,
    String? deviceName,
    bool createBackup = true,
  }) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      if (createBackup) {
        await _createBackup();
      }

      final data = await exportReplaceRules(
        rules: rules,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      await _webDavService.upload(_syncPath, data);
      AppLogger.instance.info('Replace rules uploaded to WebDAV');
    } catch (e) {
      AppLogger.instance.error('Failed to upload replace rules to WebDAV: $e');
      rethrow;
    }
  }

  /// Download replace rules from WebDAV
  Future<ReplaceRuleSync?> downloadFromWebDav() async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final exists = await _webDavService.exists(_syncPath);
      if (!exists) {
        AppLogger.instance.info('No replace rules found on WebDAV');
        return null;
      }

      final data = await _webDavService.download(_syncPath);
      return await importReplaceRules(data);
    } catch (e) {
      AppLogger.instance.error(
        'Failed to download replace rules from WebDAV: $e',
      );
      rethrow;
    }
  }

  /// Synchronize replace rules (bidirectional)
  Future<void> synchronize({
    required RuleConflictResolution defaultResolution,
    String? deviceId,
    String? deviceName,
    VoidCallback? onProgress,
  }) async {
    try {
      final localRules = await _replaceRuleRepository.getAllReplaceRules();
      final localSync = ReplaceRuleSync.create(
        replaceRules: localRules,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      final remoteSync = await downloadFromWebDav();

      if (remoteSync == null) {
        await uploadToWebDav(
          rules: localRules,
          deviceId: deviceId,
          deviceName: deviceName,
        );
        return;
      }

      final conflicts = _detectConflicts(localSync, remoteSync);

      if (conflicts.isEmpty) {
        await _mergeRules(localRules, remoteSync.replaceRules);
        await uploadToWebDav(
          rules: await _replaceRuleRepository.getAllReplaceRules(),
          deviceId: deviceId,
          deviceName: deviceName,
        );
        return;
      }

      final resolved = _resolveConflicts(conflicts, defaultResolution);
      await _applyResolvedRules(resolved);
      final mergedRules = await _replaceRuleRepository.getAllReplaceRules();
      await uploadToWebDav(
        rules: mergedRules,
        deviceId: deviceId,
        deviceName: deviceName,
      );

      onProgress?.call();
    } catch (e) {
      AppLogger.instance.error('Failed to synchronize replace rules: $e');
      rethrow;
    }
  }

  /// Detect conflicts between local and remote rules
  List<ReplaceRuleSyncConflict> _detectConflicts(
    ReplaceRuleSync localSync,
    ReplaceRuleSync remoteSync,
  ) {
    final conflicts = <ReplaceRuleSyncConflict>[];
    final localMap = localSync.rulesById;
    final remoteMap = remoteSync.rulesById;

    final allIds = {...localMap.keys, ...remoteMap.keys};

    for (final id in allIds) {
      final local = localMap[id];
      final remote = remoteMap[id];

      if (local == null) {
        conflicts.add(
          ReplaceRuleSyncConflict(
            ruleId: id,
            remoteRule: remote,
            conflictType: RuleConflictType.remoteOnly,
          ),
        );
      } else if (remote == null) {
        conflicts.add(
          ReplaceRuleSyncConflict(
            ruleId: id,
            localRule: local,
            conflictType: RuleConflictType.localOnly,
          ),
        );
      } else if (local.pattern != remote.pattern ||
          local.replacement != remote.replacement) {
        conflicts.add(
          ReplaceRuleSyncConflict(
            ruleId: id,
            localRule: local,
            remoteRule: remote,
            conflictType: RuleConflictType.patternMismatch,
          ),
        );
      }
    }

    return conflicts;
  }

  /// Resolve conflicts
  List<ReplaceRuleSyncConflict> _resolveConflicts(
    List<ReplaceRuleSyncConflict> conflicts,
    RuleConflictResolution defaultResolution,
  ) {
    return conflicts.map((conflict) {
      return conflict.copyWith(resolution: defaultResolution);
    }).toList();
  }

  /// Apply resolved rules
  Future<void> _applyResolvedRules(
    List<ReplaceRuleSyncConflict> resolved,
  ) async {
    final rulesToSave = <ReplaceRule>[];

    for (final conflict in resolved) {
      final rule = conflict.resolvedRule;
      if (rule != null) {
        rulesToSave.add(rule);
      }
    }

    if (rulesToSave.isNotEmpty) {
      await _replaceRuleRepository.insertOrUpdateRules(rulesToSave);
    }
  }

  /// Merge rules without conflicts
  Future<void> _mergeRules(
    List<ReplaceRule> localRules,
    List<ReplaceRule> remoteRules,
  ) async {
    final rulesToSave = [...remoteRules];
    final remoteIds = remoteRules.map((r) => r.id).toSet();

    for (final local in localRules) {
      if (!remoteIds.contains(local.id)) {
        rulesToSave.add(local);
      }
    }

    if (rulesToSave.isNotEmpty) {
      await _replaceRuleRepository.insertOrUpdateRules(rulesToSave);
    }
  }

  /// Create backup
  Future<void> _createBackup() async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final backupFileName = 'replace_rules_$timestamp.json';
      final backupPath = '$_backupPath/$backupFileName';

      final data = await exportReplaceRules();
      await _webDavService.upload(backupPath, data);

      AppLogger.instance.info('Replace rules backup created: $backupFileName');
    } catch (e) {
      AppLogger.instance.warning('Failed to create replace rules backup: $e');
    }
  }

  /// List backups
  Future<List<String>> listBackups() async {
    if (!_webDavService.isConfigured) return [];

    try {
      final files = await _webDavService.listFiles(_backupPath);
      return files
          .where((f) => f.startsWith('replace_rules_') && f.endsWith('.json'))
          .toList()
        ..sort((a, b) => b.compareTo(a));
    } catch (e) {
      AppLogger.instance.error('Failed to list replace rule backups: $e');
      return [];
    }
  }

  /// Restore from backup
  Future<void> restoreFromBackup(String backupFileName) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final backupPath = '$_backupPath/$backupFileName';
      final data = await _webDavService.download(backupPath);
      final sync = await importReplaceRules(data);

      await _replaceRuleRepository.insertOrUpdateRules(sync.replaceRules);
      AppLogger.instance.info('Replace rules restored from: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to restore replace rules: $e');
      rethrow;
    }
  }

  /// Delete backup
  Future<void> deleteBackup(String backupFileName) async {
    if (!_webDavService.isConfigured) {
      throw Exception('WebDAV is not configured');
    }

    try {
      final backupPath = '$_backupPath/$backupFileName';
      await _webDavService.delete(backupPath);
      AppLogger.instance.info('Replace rule backup deleted: $backupFileName');
    } catch (e) {
      AppLogger.instance.error('Failed to delete replace rule backup: $e');
      rethrow;
    }
  }
}
