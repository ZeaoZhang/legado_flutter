import 'dart:io';
import 'dart:convert';
import 'package:path/path.dart' as path;
import 'package:crypto/crypto.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 备份类型
enum BackupType {
  /// 完整备份
  full,

  /// 增量备份
  incremental,

  /// 差异备份
  differential,
}

/// 备份策略配置
class BackupConfig {
  /// 自动备份间隔
  final Duration autoBackupInterval;

  /// 保留备份数量
  final int maxBackupCount;

  /// 备份压缩
  final bool enableCompression;

  /// 备份加密
  final bool enableEncryption;

  /// 增量备份间隔
  final Duration incrementalInterval;

  /// 完整备份间隔
  final Duration fullBackupInterval;

  const BackupConfig({
    this.autoBackupInterval = const Duration(days: 1),
    this.maxBackupCount = 10,
    this.enableCompression = true,
    this.enableEncryption = false,
    this.incrementalInterval = const Duration(hours: 6),
    this.fullBackupInterval = const Duration(days: 7),
  });
}

/// 备份项信息
class BackupItem {
  final String id;
  final String name;
  final BackupType type;
  final DateTime createTime;
  final int size;
  final String path;
  final String checksum;
  final Map<String, dynamic> metadata;

  const BackupItem({
    required this.id,
    required this.name,
    required this.type,
    required this.createTime,
    required this.size,
    required this.path,
    required this.checksum,
    this.metadata = const {},
  });

  factory BackupItem.fromJson(Map<String, dynamic> json) {
    return BackupItem(
      id: json['id'],
      name: json['name'],
      type: BackupType.values[json['type']],
      createTime: DateTime.fromMillisecondsSinceEpoch(json['createTime']),
      size: json['size'],
      path: json['path'],
      checksum: json['checksum'],
      metadata: Map<String, dynamic>.from(json['metadata'] ?? {}),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type': type.index,
      'createTime': createTime.millisecondsSinceEpoch,
      'size': size,
      'path': path,
      'checksum': checksum,
      'metadata': metadata,
    };
  }

  String get formattedSize {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

/// 恢复选项
class RestoreOptions {
  /// 覆盖现有文件
  final bool overwriteExisting;

  /// 恢复到指定目录
  final String? targetDirectory;

  /// 恢复指定文件类型
  final List<String>? fileTypes;

  /// 验证文件完整性
  final bool verifyIntegrity;

  const RestoreOptions({
    this.overwriteExisting = false,
    this.targetDirectory,
    this.fileTypes,
    this.verifyIntegrity = true,
  });
}

/// 备份进度回调
typedef BackupProgressCallback =
    void Function(String operation, double progress, String currentFile);

/// 文件备份和恢复服务
class BackupRecoveryService {
  static BackupRecoveryService? _instance;
  late final FileService _fileService;
  late BackupConfig _config;

  // 备份状态
  bool _isBackupRunning = false;
  bool _isRestoreRunning = false;

  // 备份记录
  final List<BackupItem> _backupHistory = [];

  BackupRecoveryService._internal({BackupConfig? config}) {
    _fileService = FileService();
    _config = config ?? const BackupConfig();
    _loadBackupHistory();
  }

  factory BackupRecoveryService({BackupConfig? config}) {
    _instance ??= BackupRecoveryService._internal(config: config);
    return _instance!;
  }

  /// 更新配置
  void updateConfig(BackupConfig config) {
    _config = config;
    AppLogger.instance.debug('[BACKUP] Updated backup config');
  }

  /// 获取备份历史
  List<BackupItem> get backupHistory => List.unmodifiable(_backupHistory);

  /// 是否正在备份
  bool get isBackupRunning => _isBackupRunning;

  /// 是否正在恢复
  bool get isRestoreRunning => _isRestoreRunning;

  /// 创建完整备份
  Future<BackupItem?> createFullBackup({
    String? name,
    BackupProgressCallback? onProgress,
  }) async {
    if (_isBackupRunning) {
      AppLogger.instance.debug('[BACKUP] Backup already running');
      return null;
    }

    _isBackupRunning = true;

    try {
      name ??= 'full_backup_${DateTime.now().millisecondsSinceEpoch}';

      onProgress?.call('准备备份', 0.0, '');

      final backupId = _generateBackupId();
      final backupDir = await _createBackupDirectory(backupId);

      // 获取需要备份的目录
      final booksDir = await _fileService.getBooksDirectory();
      final sourcesDir = await _fileService.getSourcesDirectory();

      int totalSize = 0;
      int processedSize = 0;

      // 计算总大小
      onProgress?.call('计算备份大小', 0.1, '');
      totalSize += await _getDirectorySize(booksDir);
      totalSize += await _getDirectorySize(sourcesDir);

      // 备份书籍文件
      onProgress?.call('备份书籍文件', 0.2, '');
      await _backupDirectory(
        booksDir,
        Directory(path.join(backupDir.path, 'books')),
        (size, fileName) {
          processedSize += size;
          final progress = 0.2 + (processedSize / totalSize) * 0.6;
          onProgress?.call('备份书籍文件', progress, fileName);
        },
      );

      // 备份书源文件
      onProgress?.call('备份书源文件', 0.7, '');
      await _backupDirectory(
        sourcesDir,
        Directory(path.join(backupDir.path, 'sources')),
        (size, fileName) {
          processedSize += size;
          final progress = 0.7 + (processedSize / totalSize) * 0.2;
          onProgress?.call('备份书源文件', progress, fileName);
        },
      );

      // 备份配置文件
      onProgress?.call('备份配置文件', 0.9, '');
      await _backupConfiguration(backupDir);

      // 创建备份信息文件
      final backupSize = await _getDirectorySize(backupDir);
      final checksum = await _calculateDirectoryChecksum(backupDir);

      final backupItem = BackupItem(
        id: backupId,
        name: name,
        type: BackupType.full,
        createTime: DateTime.now(),
        size: backupSize,
        path: backupDir.path,
        checksum: checksum,
        metadata: {
          'version': '1.0',
          'platform': Platform.operatingSystem,
          'compression': _config.enableCompression,
          'encryption': _config.enableEncryption,
        },
      );

      await _saveBackupInfo(backupItem);
      _backupHistory.add(backupItem);
      await _saveBackupHistory();

      // 清理旧备份
      await _cleanupOldBackups();

      onProgress?.call('备份完成', 1.0, '');
      AppLogger.instance.debug(
        '[BACKUP] Full backup created: ${backupItem.id}',
      );

      return backupItem;
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to create full backup: $e',
      );
      return null;
    } finally {
      _isBackupRunning = false;
    }
  }

  /// 创建增量备份
  Future<BackupItem?> createIncrementalBackup({
    String? name,
    BackupProgressCallback? onProgress,
  }) async {
    if (_isBackupRunning) {
      AppLogger.instance.debug('[BACKUP] Backup already running');
      return null;
    }

    // 查找最近的完整备份
    final lastFullBackup = _backupHistory
        .where((item) => item.type == BackupType.full)
        .cast<BackupItem?>()
        .reduce(
          (a, b) =>
              (a?.createTime.isAfter(b?.createTime ?? DateTime(0)) ?? false)
              ? a
              : b,
        );

    if (lastFullBackup == null) {
      AppLogger.instance.debug(
        '[BACKUP] No full backup found, creating full backup instead',
      );
      return await createFullBackup(name: name, onProgress: onProgress);
    }

    _isBackupRunning = true;

    try {
      name ??= 'incremental_backup_${DateTime.now().millisecondsSinceEpoch}';

      onProgress?.call('准备增量备份', 0.0, '');

      final backupId = _generateBackupId();
      final backupDir = await _createBackupDirectory(backupId);

      // 获取需要备份的文件（自上次备份后修改的文件）
      final modifiedFiles = await _getModifiedFilesSince(
        lastFullBackup.createTime,
      );

      int totalFiles = modifiedFiles.length;
      int processedFiles = 0;

      for (final file in modifiedFiles) {
        try {
          final relativePath = await _getRelativePath(file.path);
          final targetFile = File(path.join(backupDir.path, relativePath));

          await targetFile.parent.create(recursive: true);
          await file.copy(targetFile.path);

          processedFiles++;
          final progress = processedFiles / totalFiles;
          onProgress?.call('备份修改文件', progress, path.basename(file.path));
        } catch (e) {
          AppLogger.instance.error(
            '[BACKUP ERROR] Failed to backup file ${file.path}: $e',
          );
        }
      }

      // 创建差异信息文件
      await _createDifferentialInfo(
        backupDir,
        lastFullBackup.id,
        modifiedFiles,
      );

      final backupSize = await _getDirectorySize(backupDir);
      final checksum = await _calculateDirectoryChecksum(backupDir);

      final backupItem = BackupItem(
        id: backupId,
        name: name,
        type: BackupType.incremental,
        createTime: DateTime.now(),
        size: backupSize,
        path: backupDir.path,
        checksum: checksum,
        metadata: {
          'version': '1.0',
          'platform': Platform.operatingSystem,
          'baseBackup': lastFullBackup.id,
          'modifiedFiles': modifiedFiles.length,
        },
      );

      await _saveBackupInfo(backupItem);
      _backupHistory.add(backupItem);
      await _saveBackupHistory();

      onProgress?.call('增量备份完成', 1.0, '');
      AppLogger.instance.debug(
        '[BACKUP] Incremental backup created: ${backupItem.id}',
      );

      return backupItem;
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to create incremental backup: $e',
      );
      return null;
    } finally {
      _isBackupRunning = false;
    }
  }

  /// 恢复备份
  Future<bool> restoreBackup(
    String backupId, {
    RestoreOptions? options,
    BackupProgressCallback? onProgress,
  }) async {
    if (_isRestoreRunning) {
      AppLogger.instance.debug('[BACKUP] Restore already running');
      return false;
    }

    options ??= const RestoreOptions();

    final backupItem = _backupHistory.firstWhere(
      (item) => item.id == backupId,
      orElse: () => throw ArgumentError('Backup not found: $backupId'),
    );

    _isRestoreRunning = true;

    try {
      onProgress?.call('准备恢复', 0.0, '');

      // 验证备份完整性
      if (options.verifyIntegrity) {
        onProgress?.call('验证备份完整性', 0.1, '');
        final isValid = await _verifyBackupIntegrity(backupItem);
        if (!isValid) {
          throw Exception('Backup integrity verification failed');
        }
      }

      if (backupItem.type == BackupType.incremental) {
        return await _restoreIncrementalBackup(backupItem, options, onProgress);
      } else {
        return await _restoreFullBackup(backupItem, options, onProgress);
      }
    } catch (e) {
      AppLogger.instance.error('[BACKUP ERROR] Failed to restore backup: $e');
      return false;
    } finally {
      _isRestoreRunning = false;
    }
  }

  /// 删除备份
  Future<bool> deleteBackup(String backupId) async {
    try {
      final backupItem = _backupHistory.firstWhere(
        (item) => item.id == backupId,
        orElse: () => throw ArgumentError('Backup not found: $backupId'),
      );

      final backupDir = Directory(backupItem.path);
      if (await backupDir.exists()) {
        await backupDir.delete(recursive: true);
      }

      _backupHistory.removeWhere((item) => item.id == backupId);
      await _saveBackupHistory();

      AppLogger.instance.debug('[BACKUP] Deleted backup: $backupId');
      return true;
    } catch (e) {
      AppLogger.instance.error('[BACKUP ERROR] Failed to delete backup: $e');
      return false;
    }
  }

  /// 清理所有备份
  Future<bool> cleanupAllBackups() async {
    try {
      for (final backup in _backupHistory) {
        final backupDir = Directory(backup.path);
        if (await backupDir.exists()) {
          await backupDir.delete(recursive: true);
        }
      }

      _backupHistory.clear();
      await _saveBackupHistory();

      AppLogger.instance.debug('[BACKUP] Cleaned up all backups');
      return true;
    } catch (e) {
      AppLogger.instance.error('[BACKUP ERROR] Failed to cleanup backups: $e');
      return false;
    }
  }

  /// 生成备份ID
  String _generateBackupId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final random = DateTime.now().microsecondsSinceEpoch % 10000;
    return 'backup_${timestamp}_$random';
  }

  /// 创建备份目录
  Future<Directory> _createBackupDirectory(String backupId) async {
    final backupRootDir = await _fileService.getBackupDirectory();
    final backupDir = Directory(path.join(backupRootDir.path, backupId));
    await backupDir.create(recursive: true);
    return backupDir;
  }

  /// 备份目录
  Future<void> _backupDirectory(
    Directory sourceDir,
    Directory targetDir,
    void Function(int size, String fileName) onProgress,
  ) async {
    if (!await sourceDir.exists()) return;

    await targetDir.create(recursive: true);

    await for (final entity in sourceDir.list(recursive: true)) {
      if (entity is File) {
        try {
          final relativePath = path.relative(entity.path, from: sourceDir.path);
          final targetFile = File(path.join(targetDir.path, relativePath));

          await targetFile.parent.create(recursive: true);
          await entity.copy(targetFile.path);

          final fileSize = await entity.length();
          onProgress(fileSize, path.basename(entity.path));
        } catch (e) {
          AppLogger.instance.error(
            '[BACKUP ERROR] Failed to backup file ${entity.path}: $e',
          );
        }
      }
    }
  }

  /// 备份配置文件
  Future<void> _backupConfiguration(Directory backupDir) async {
    try {
      final configDir = Directory(path.join(backupDir.path, 'config'));
      await configDir.create(recursive: true);

      // 备份应用配置（这里可以添加具体的配置文件备份逻辑）
      final configFile = File(path.join(configDir.path, 'app_config.json'));
      await configFile.writeAsString(
        jsonEncode({
          'backupTime': DateTime.now().toIso8601String(),
          'version': '1.0',
          'platform': Platform.operatingSystem,
        }),
      );
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to backup configuration: $e',
      );
    }
  }

  /// 获取自指定时间以来修改的文件
  Future<List<File>> _getModifiedFilesSince(DateTime since) async {
    final modifiedFiles = <File>[];

    try {
      final booksDir = await _fileService.getBooksDirectory();
      final sourcesDir = await _fileService.getSourcesDirectory();

      for (final dir in [booksDir, sourcesDir]) {
        await for (final entity in dir.list(recursive: true)) {
          if (entity is File) {
            final stat = entity.statSync();
            if (stat.modified.isAfter(since)) {
              modifiedFiles.add(entity);
            }
          }
        }
      }
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to get modified files: $e',
      );
    }

    return modifiedFiles;
  }

  /// 创建差异信息文件
  Future<void> _createDifferentialInfo(
    Directory backupDir,
    String baseBackupId,
    List<File> modifiedFiles,
  ) async {
    try {
      final modifiedFilesData = await Future.wait(
        modifiedFiles.map(
          (file) async => {
            'path': await _getRelativePath(file.path),
            'size': await file.length(),
            'modified': file.statSync().modified.toIso8601String(),
          },
        ),
      );

      final diffInfo = {
        'baseBackup': baseBackupId,
        'modifiedFiles': modifiedFilesData,
      };

      final diffFile = File(path.join(backupDir.path, 'differential.json'));
      await diffFile.writeAsString(jsonEncode(diffInfo));
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to create differential info: $e',
      );
    }
  }

  /// 获取相对路径
  Future<String> _getRelativePath(String filePath) async {
    final appDir = await _fileService.getAppDocumentsDirectory();
    return path.relative(filePath, from: appDir.path);
  }

  /// 计算目录大小
  Future<int> _getDirectorySize(Directory directory) async {
    int size = 0;

    try {
      if (await directory.exists()) {
        await for (final entity in directory.list(recursive: true)) {
          if (entity is File) {
            size += await entity.length();
          }
        }
      }
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to calculate directory size: $e',
      );
    }

    return size;
  }

  /// 计算目录校验和
  Future<String> _calculateDirectoryChecksum(Directory directory) async {
    try {
      final files = <String>[];

      await for (final entity in directory.list(recursive: true)) {
        if (entity is File) {
          final content = await entity.readAsBytes();
          final fileHash = sha256.convert(content).toString();
          files.add(
            '${path.relative(entity.path, from: directory.path)}:$fileHash',
          );
        }
      }

      files.sort();
      final combined = files.join('|');
      return sha256.convert(utf8.encode(combined)).toString();
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to calculate checksum: $e',
      );
      return '';
    }
  }

  /// 保存备份信息
  Future<void> _saveBackupInfo(BackupItem backupItem) async {
    try {
      final infoFile = File(path.join(backupItem.path, 'backup_info.json'));
      await infoFile.writeAsString(jsonEncode(backupItem.toJson()));
    } catch (e) {
      AppLogger.instance.error('[BACKUP ERROR] Failed to save backup info: $e');
    }
  }

  /// 验证备份完整性
  Future<bool> _verifyBackupIntegrity(BackupItem backupItem) async {
    try {
      final backupDir = Directory(backupItem.path);
      if (!await backupDir.exists()) {
        return false;
      }

      final currentChecksum = await _calculateDirectoryChecksum(backupDir);
      return currentChecksum == backupItem.checksum;
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to verify backup integrity: $e',
      );
      return false;
    }
  }

  /// 恢复完整备份
  Future<bool> _restoreFullBackup(
    BackupItem backupItem,
    RestoreOptions options,
    BackupProgressCallback? onProgress,
  ) async {
    try {
      final backupDir = Directory(backupItem.path);
      final appDir = await _fileService.getAppDocumentsDirectory();

      // 计算需要恢复的文件数量
      final files = <File>[];
      await for (final entity in backupDir.list(recursive: true)) {
        if (entity is File && !entity.path.endsWith('backup_info.json')) {
          files.add(entity);
        }
      }

      int processedFiles = 0;

      for (final file in files) {
        try {
          final relativePath = path.relative(file.path, from: backupDir.path);
          final targetPath = path.join(
            options.targetDirectory ?? appDir.path,
            relativePath,
          );

          final targetFile = File(targetPath);

          // 检查是否需要覆盖
          if (await targetFile.exists() && !options.overwriteExisting) {
            continue;
          }

          // 检查文件类型过滤
          if (options.fileTypes != null) {
            final ext = path.extension(file.path).toLowerCase();
            if (!options.fileTypes!.contains(ext)) {
              continue;
            }
          }

          await targetFile.parent.create(recursive: true);
          await file.copy(targetFile.path);

          processedFiles++;
          final progress = processedFiles / files.length;
          onProgress?.call('恢复文件', progress, path.basename(file.path));
        } catch (e) {
          AppLogger.instance.error(
            '[BACKUP ERROR] Failed to restore file ${file.path}: $e',
          );
        }
      }

      onProgress?.call('恢复完成', 1.0, '');
      AppLogger.instance.debug('[BACKUP] Full backup restored successfully');
      return true;
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to restore full backup: $e',
      );
      return false;
    }
  }

  /// 恢复增量备份
  Future<bool> _restoreIncrementalBackup(
    BackupItem backupItem,
    RestoreOptions options,
    BackupProgressCallback? onProgress,
  ) async {
    try {
      // 首先需要恢复基础的完整备份
      final baseBackupId = backupItem.metadata['baseBackup'] as String?;
      if (baseBackupId == null) {
        throw Exception('Base backup ID not found');
      }

      final baseBackup = _backupHistory.firstWhere(
        (item) => item.id == baseBackupId,
        orElse: () => throw Exception('Base backup not found: $baseBackupId'),
      );

      onProgress?.call('恢复基础备份', 0.0, '');
      final baseRestored = await _restoreFullBackup(baseBackup, options, (
        op,
        progress,
        file,
      ) {
        onProgress?.call('恢复基础备份', progress * 0.7, file);
      });

      if (!baseRestored) {
        throw Exception('Failed to restore base backup');
      }

      // 然后恢复增量部分
      onProgress?.call('恢复增量部分', 0.7, '');
      return await _restoreFullBackup(backupItem, options, (
        op,
        progress,
        file,
      ) {
        onProgress?.call('恢复增量部分', 0.7 + progress * 0.3, file);
      });
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to restore incremental backup: $e',
      );
      return false;
    }
  }

  /// 清理旧备份
  Future<void> _cleanupOldBackups() async {
    if (_backupHistory.length <= _config.maxBackupCount) {
      return;
    }

    try {
      // 按创建时间排序，保留最新的备份
      _backupHistory.sort((a, b) => b.createTime.compareTo(a.createTime));

      final backupsToDelete = _backupHistory
          .skip(_config.maxBackupCount)
          .toList();

      for (final backup in backupsToDelete) {
        await deleteBackup(backup.id);
      }

      AppLogger.instance.debug(
        '[BACKUP] Cleaned up ${backupsToDelete.length} old backups',
      );
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to cleanup old backups: $e',
      );
    }
  }

  /// 加载备份历史
  Future<void> _loadBackupHistory() async {
    try {
      final backupDir = await _fileService.getBackupDirectory();
      final historyFile = File(
        path.join(backupDir.path, 'backup_history.json'),
      );

      if (await historyFile.exists()) {
        final content = await historyFile.readAsString();
        final List<dynamic> json = jsonDecode(content);

        _backupHistory.clear();
        for (final item in json) {
          _backupHistory.add(BackupItem.fromJson(item));
        }

        AppLogger.instance.debug(
          '[BACKUP] Loaded ${_backupHistory.length} backup items',
        );
      }
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to load backup history: $e',
      );
    }
  }

  /// 保存备份历史
  Future<void> _saveBackupHistory() async {
    try {
      final backupDir = await _fileService.getBackupDirectory();
      final historyFile = File(
        path.join(backupDir.path, 'backup_history.json'),
      );

      final json = _backupHistory.map((item) => item.toJson()).toList();
      await historyFile.writeAsString(jsonEncode(json));
    } catch (e) {
      AppLogger.instance.error(
        '[BACKUP ERROR] Failed to save backup history: $e',
      );
    }
  }
}
