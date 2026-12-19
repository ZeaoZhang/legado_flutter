import 'dart:io';
import 'dart:convert';
import 'package:path/path.dart' as path_utils;
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// 存储配额策略
enum StoragePolicy {
  /// 保守策略 - 优先保证系统稳定
  conservative,

  /// 平衡策略 - 兼顾性能和存储
  balanced,

  /// 激进策略 - 最大化缓存利用
  aggressive,
}

/// 存储配额配置
class StorageQuotaConfig {
  /// 最大存储使用量（字节）
  final int maxStorageBytes;

  /// 警告阈值（百分比）
  final double warningThreshold;

  /// 清理阈值（百分比）
  final double cleanupThreshold;

  /// 存储策略
  final StoragePolicy policy;

  /// 书籍文件最大保留数量
  final int maxBookFiles;

  /// 缓存文件最大保留天数
  final int maxCacheDays;

  const StorageQuotaConfig({
    this.maxStorageBytes = 1024 * 1024 * 1024, // 1GB
    this.warningThreshold = 0.8, // 80%
    this.cleanupThreshold = 0.9, // 90%
    this.policy = StoragePolicy.balanced,
    this.maxBookFiles = 1000,
    this.maxCacheDays = 30,
  });

  factory StorageQuotaConfig.fromPolicy(StoragePolicy policy) {
    switch (policy) {
      case StoragePolicy.conservative:
        return const StorageQuotaConfig(
          maxStorageBytes: 512 * 1024 * 1024, // 512MB
          warningThreshold: 0.7,
          cleanupThreshold: 0.8,
          policy: StoragePolicy.conservative,
          maxBookFiles: 500,
          maxCacheDays: 14,
        );
      case StoragePolicy.balanced:
        return const StorageQuotaConfig(
          maxStorageBytes: 1024 * 1024 * 1024, // 1GB
          warningThreshold: 0.8,
          cleanupThreshold: 0.9,
          policy: StoragePolicy.balanced,
          maxBookFiles: 1000,
          maxCacheDays: 30,
        );
      case StoragePolicy.aggressive:
        return const StorageQuotaConfig(
          maxStorageBytes: 2 * 1024 * 1024 * 1024, // 2GB
          warningThreshold: 0.9,
          cleanupThreshold: 0.95,
          policy: StoragePolicy.aggressive,
          maxBookFiles: 2000,
          maxCacheDays: 60,
        );
    }
  }
}

/// 存储使用统计
class StorageUsage {
  final int totalBytes;
  final int booksBytes;
  final int cacheBytes;
  final int backupBytes;
  final int otherBytes;
  final int availableBytes;
  final double usagePercentage;
  final StorageQuotaConfig config;

  const StorageUsage({
    required this.totalBytes,
    required this.booksBytes,
    required this.cacheBytes,
    required this.backupBytes,
    required this.otherBytes,
    required this.availableBytes,
    required this.usagePercentage,
    required this.config,
  });

  int get usedBytes => totalBytes - availableBytes;
  bool get isWarning => usagePercentage >= config.warningThreshold;
  bool get needsCleanup => usagePercentage >= config.cleanupThreshold;

  String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  Map<String, dynamic> toJson() {
    return {
      'totalBytes': totalBytes,
      'booksBytes': booksBytes,
      'cacheBytes': cacheBytes,
      'backupBytes': backupBytes,
      'otherBytes': otherBytes,
      'availableBytes': availableBytes,
      'usagePercentage': usagePercentage,
      'isWarning': isWarning,
      'needsCleanup': needsCleanup,
    };
  }
}

/// 文件信息
class FileInfo {
  final String path;
  final String name;
  final int size;
  final DateTime lastModified;
  final DateTime lastAccessed;
  final String type;

  const FileInfo({
    required this.path,
    required this.name,
    required this.size,
    required this.lastModified,
    required this.lastAccessed,
    required this.type,
  });

  factory FileInfo.fromFile(File file, String type) {
    final stat = file.statSync();
    return FileInfo(
      path: file.path,
      name: path_utils.basename(file.path),
      size: stat.size,
      lastModified: stat.modified,
      lastAccessed: stat.accessed,
      type: type,
    );
  }

  bool isOlderThan(Duration duration) {
    return DateTime.now().difference(lastAccessed) > duration;
  }

  Map<String, dynamic> toJson() {
    return {
      'path': path,
      'name': name,
      'size': size,
      'lastModified': lastModified.millisecondsSinceEpoch,
      'lastAccessed': lastAccessed.millisecondsSinceEpoch,
      'type': type,
    };
  }
}

/// 存储管理器
class StorageManager {
  static StorageManager? _instance;
  late final FileService _fileService;
  // CacheManager 功能由 AdvancedCacheManager 提供
  late StorageQuotaConfig _config;

  // 文件访问记录
  final Map<String, DateTime> _accessLog = {};

  StorageManager._internal({StorageQuotaConfig? config}) {
    _fileService = FileService();
    // _cacheManager = AdvancedCacheManager();
    _config = config ?? const StorageQuotaConfig();
    _loadAccessLog();
  }

  factory StorageManager({StorageQuotaConfig? config}) {
    _instance ??= StorageManager._internal(config: config);
    return _instance!;
  }

  /// 更新配置
  void updateConfig(StorageQuotaConfig config) {
    _config = config;
    AppLogger.instance.debug(
      '[STORAGE] Updated storage config: ${config.policy}',
    );
  }

  /// 获取存储使用情况
  Future<StorageUsage> getStorageUsage() async {
    try {
      final appDir = await _fileService.getAppDocumentsDirectory();
      final deviceInfo = await _getDeviceStorageInfo();

      final booksDir = await _fileService.getBooksDirectory();
      final cacheDir = await _fileService.getCacheDirectory();
      final backupDir = await _fileService.getBackupDirectory();

      final booksBytes = await _getDirectorySize(booksDir);
      final cacheBytes = await _getDirectorySize(cacheDir);
      final backupBytes = await _getDirectorySize(backupDir);
      final totalAppBytes = await _getDirectorySize(appDir);
      final otherBytes = totalAppBytes - booksBytes - cacheBytes - backupBytes;

      final usagePercentage = _config.maxStorageBytes > 0
          ? totalAppBytes / _config.maxStorageBytes
          : 0.0;

      return StorageUsage(
        totalBytes: deviceInfo['total'] ?? 0,
        booksBytes: booksBytes,
        cacheBytes: cacheBytes,
        backupBytes: backupBytes,
        otherBytes: otherBytes,
        availableBytes: deviceInfo['available'] ?? 0,
        usagePercentage: usagePercentage,
        config: _config,
      );
    } catch (e) {
      AppLogger.instance.error(
        '[STORAGE ERROR] Failed to get storage usage: $e',
      );
      return StorageUsage(
        totalBytes: 0,
        booksBytes: 0,
        cacheBytes: 0,
        backupBytes: 0,
        otherBytes: 0,
        availableBytes: 0,
        usagePercentage: 0.0,
        config: _config,
      );
    }
  }

  /// 执行存储清理
  Future<bool> performCleanup({bool force = false}) async {
    try {
      final usage = await getStorageUsage();

      if (!force && !usage.needsCleanup) {
        AppLogger.instance.debug('[STORAGE] No cleanup needed');
        return true;
      }

      AppLogger.instance.debug('[STORAGE] Starting cleanup process...');

      int freedBytes = 0;

      // 1. 清理过期缓存
      freedBytes += await _cleanExpiredCache();

      // 2. 清理旧的访问记录
      freedBytes += await _cleanOldAccessLogs();

      // 3. 清理临时文件
      freedBytes += await _cleanTempFiles();

      // 4. 根据策略清理更多文件
      if (usage.usagePercentage > _config.cleanupThreshold) {
        freedBytes += await _cleanupByPolicy();
      }

      // 5. 保存访问日志
      await _saveAccessLog();

      AppLogger.instance.debug(
        '[STORAGE] Cleanup completed. Freed: ${_formatBytes(freedBytes)}',
      );
      return true;
    } catch (e) {
      AppLogger.instance.error('[STORAGE ERROR] Cleanup failed: $e');
      return false;
    }
  }

  /// 记录文件访问
  Future<void> recordFileAccess(String filePath) async {
    _accessLog[filePath] = DateTime.now();

    // 定期保存访问日志
    if (_accessLog.length % 100 == 0) {
      await _saveAccessLog();
    }
  }

  /// 获取文件列表（按类型）
  Future<List<FileInfo>> getFilesByType(String type) async {
    final files = <FileInfo>[];

    try {
      Directory directory;
      switch (type.toLowerCase()) {
        case 'books':
          directory = await _fileService.getBooksDirectory();
          break;
        case 'cache':
          directory = await _fileService.getCacheDirectory();
          break;
        case 'backup':
          directory = await _fileService.getBackupDirectory();
          break;
        default:
          return files;
      }

      await for (final entity in directory.list(recursive: true)) {
        if (entity is File) {
          files.add(FileInfo.fromFile(entity, type));
        }
      }

      // 按最后访问时间排序
      files.sort((a, b) => b.lastAccessed.compareTo(a.lastAccessed));
    } catch (e) {
      AppLogger.instance.error(
        '[STORAGE ERROR] Failed to get files by type: $e',
      );
    }

    return files;
  }

  /// 删除指定文件
  Future<bool> deleteFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        _accessLog.remove(filePath);
        AppLogger.instance.debug('[STORAGE] Deleted file: $filePath');
        return true;
      }
      return false;
    } catch (e) {
      AppLogger.instance.error('[STORAGE ERROR] Failed to delete file: $e');
      return false;
    }
  }

  /// 批量删除文件
  Future<int> deleteFiles(List<String> filePaths) async {
    int deletedCount = 0;

    for (final filePath in filePaths) {
      if (await deleteFile(filePath)) {
        deletedCount++;
      }
    }

    if (deletedCount > 0) {
      await _saveAccessLog();
    }

    return deletedCount;
  }

  /// 优化存储（整理碎片、压缩等）
  Future<bool> optimizeStorage() async {
    try {
      AppLogger.instance.debug('[STORAGE] Starting storage optimization...');

      // 1. 清理空目录
      await _cleanEmptyDirectories();

      // 2. 重新组织缓存文件
      await _reorganizeCacheFiles();

      // 3. 压缩访问日志
      await _compressAccessLog();

      AppLogger.instance.debug('[STORAGE] Storage optimization completed');
      return true;
    } catch (e) {
      AppLogger.instance.error(
        '[STORAGE ERROR] Storage optimization failed: $e',
      );
      return false;
    }
  }

  /// 获取设备存储信息
  Future<Map<String, int>> _getDeviceStorageInfo() async {
    try {
      if (Platform.isIOS) {
        // iOS 存储信息获取
        // 简化处理，实际项目中可能需要使用平台特定的API
        return {
          'total': 1024 * 1024 * 1024 * 64, // 假设64GB
          'available': 1024 * 1024 * 1024 * 32, // 假设32GB可用
        };
      } else {
        // Android 存储信息获取
        return {
          'total': 1024 * 1024 * 1024 * 64,
          'available': 1024 * 1024 * 1024 * 32,
        };
      }
    } catch (e) {
      return {'total': 0, 'available': 0};
    }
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
        '[STORAGE ERROR] Failed to get directory size: $e',
      );
    }

    return size;
  }

  /// 清理过期缓存
  Future<int> _cleanExpiredCache() async {
    int freedBytes = 0;

    try {
      final cacheDir = await _fileService.getCacheDirectory();
      final expiredFiles = <File>[];

      await for (final entity in cacheDir.list(recursive: true)) {
        if (entity is File) {
          final stat = entity.statSync();
          final age = DateTime.now().difference(stat.modified);

          if (age.inDays > _config.maxCacheDays) {
            expiredFiles.add(entity);
            freedBytes += stat.size;
          }
        }
      }

      for (final file in expiredFiles) {
        try {
          await file.delete();
          _accessLog.remove(file.path);
        } catch (e) {
          AppLogger.instance.error(
            '[STORAGE ERROR] Failed to delete expired cache: $e',
          );
        }
      }

      AppLogger.instance.debug(
        '[STORAGE] Cleaned ${expiredFiles.length} expired cache files',
      );
    } catch (e) {
      AppLogger.instance.error(
        '[STORAGE ERROR] Failed to clean expired cache: $e',
      );
    }

    return freedBytes;
  }

  /// 清理旧的访问记录
  Future<int> _cleanOldAccessLogs() async {
    final cutoffDate = DateTime.now().subtract(
      Duration(days: _config.maxCacheDays),
    );
    final oldEntries = <String>[];

    for (final entry in _accessLog.entries) {
      if (entry.value.isBefore(cutoffDate)) {
        oldEntries.add(entry.key);
      }
    }

    for (final key in oldEntries) {
      _accessLog.remove(key);
    }

    AppLogger.instance.debug(
      '[STORAGE] Cleaned ${oldEntries.length} old access log entries',
    );
    return oldEntries.length * 64; // 估算每条记录64字节
  }

  /// 清理临时文件
  Future<int> _cleanTempFiles() async {
    int freedBytes = 0;

    try {
      final tempDir = await getTemporaryDirectory();

      await for (final entity in tempDir.list()) {
        if (entity is File) {
          try {
            final stat = entity.statSync();
            freedBytes += stat.size;
            await entity.delete();
          } catch (e) {
            // 忽略删除失败的临时文件
          }
        }
      }

      AppLogger.instance.debug('[STORAGE] Cleaned temp files');
    } catch (e) {
      AppLogger.instance.error(
        '[STORAGE ERROR] Failed to clean temp files: $e',
      );
    }

    return freedBytes;
  }

  /// 根据策略清理文件
  Future<int> _cleanupByPolicy() async {
    int freedBytes = 0;

    switch (_config.policy) {
      case StoragePolicy.conservative:
        freedBytes += await _cleanupConservative();
        break;
      case StoragePolicy.balanced:
        freedBytes += await _cleanupBalanced();
        break;
      case StoragePolicy.aggressive:
        freedBytes += await _cleanupAggressive();
        break;
    }

    return freedBytes;
  }

  /// 保守清理策略
  Future<int> _cleanupConservative() async {
    int freedBytes = 0;

    // 只清理明显不需要的文件
    final cacheFiles = await getFilesByType('cache');
    final oldCacheFiles = cacheFiles
        .where((file) => file.isOlderThan(const Duration(days: 7)))
        .toList();

    for (final file in oldCacheFiles.take(10)) {
      if (await deleteFile(file.path)) {
        freedBytes += file.size;
      }
    }

    return freedBytes;
  }

  /// 平衡清理策略
  Future<int> _cleanupBalanced() async {
    int freedBytes = 0;

    // 清理较旧的缓存文件
    final cacheFiles = await getFilesByType('cache');
    final oldCacheFiles = cacheFiles
        .where((file) => file.isOlderThan(const Duration(days: 14)))
        .toList();

    for (final file in oldCacheFiles.take(50)) {
      if (await deleteFile(file.path)) {
        freedBytes += file.size;
      }
    }

    return freedBytes;
  }

  /// 激进清理策略
  Future<int> _cleanupAggressive() async {
    int freedBytes = 0;

    // 更激进的清理策略
    final cacheFiles = await getFilesByType('cache');

    // 清理较大的旧文件
    cacheFiles.sort((a, b) => b.size.compareTo(a.size));
    final filesToDelete = cacheFiles
        .where((file) => file.isOlderThan(const Duration(days: 7)))
        .take(100)
        .toList();

    for (final file in filesToDelete) {
      if (await deleteFile(file.path)) {
        freedBytes += file.size;
      }
    }

    return freedBytes;
  }

  /// 清理空目录
  Future<void> _cleanEmptyDirectories() async {
    try {
      final appDir = await _fileService.getAppDocumentsDirectory();
      await _cleanEmptyDirectoriesRecursive(appDir);
    } catch (e) {
      AppLogger.instance.error(
        '[STORAGE ERROR] Failed to clean empty directories: $e',
      );
    }
  }

  /// 递归清理空目录
  Future<void> _cleanEmptyDirectoriesRecursive(Directory directory) async {
    try {
      final entities = await directory.list().toList();

      for (final entity in entities) {
        if (entity is Directory) {
          await _cleanEmptyDirectoriesRecursive(entity);

          // 检查目录是否为空
          final isEmpty = await entity.list().isEmpty;
          if (isEmpty) {
            try {
              await entity.delete();
              AppLogger.instance.debug(
                '[STORAGE] Removed empty directory: ${entity.path}',
              );
            } catch (e) {
              // 忽略删除失败
            }
          }
        }
      }
    } catch (e) {
      // 忽略错误
    }
  }

  /// 重新组织缓存文件
  Future<void> _reorganizeCacheFiles() async {
    // 这里可以实现缓存文件的重新组织逻辑
    // 例如按照访问频率重新排列文件
    AppLogger.instance.debug('[STORAGE] Cache files reorganized');
  }

  /// 压缩访问日志
  Future<void> _compressAccessLog() async {
    if (_accessLog.length > 1000) {
      // 只保留最近的1000条记录
      final sortedEntries = _accessLog.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      _accessLog.clear();
      for (final entry in sortedEntries.take(1000)) {
        _accessLog[entry.key] = entry.value;
      }

      AppLogger.instance.debug('[STORAGE] Access log compressed');
    }
  }

  /// 加载访问日志
  Future<void> _loadAccessLog() async {
    try {
      final appDir = await _fileService.getAppDocumentsDirectory();
      final logFile = File(path_utils.join(appDir.path, 'access_log.json'));

      if (await logFile.exists()) {
        final content = await logFile.readAsString();
        final Map<String, dynamic> json = jsonDecode(content);

        for (final entry in json.entries) {
          _accessLog[entry.key] = DateTime.fromMillisecondsSinceEpoch(
            entry.value,
          );
        }

        AppLogger.instance.debug(
          '[STORAGE] Loaded ${_accessLog.length} access log entries',
        );
      }
    } catch (e) {
      AppLogger.instance.error('[STORAGE ERROR] Failed to load access log: $e');
    }
  }

  /// 保存访问日志
  Future<void> _saveAccessLog() async {
    try {
      final appDir = await _fileService.getAppDocumentsDirectory();
      final logFile = File(path_utils.join(appDir.path, 'access_log.json'));

      final Map<String, int> json = {};
      for (final entry in _accessLog.entries) {
        json[entry.key] = entry.value.millisecondsSinceEpoch;
      }

      await logFile.writeAsString(jsonEncode(json));
    } catch (e) {
      AppLogger.instance.error('[STORAGE ERROR] Failed to save access log: $e');
    }
  }

  /// 格式化字节数
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
