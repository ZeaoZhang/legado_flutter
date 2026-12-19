import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_cloud_kit/flutter_cloud_kit.dart';
import 'package:flutter_cloud_kit/types/cloud_kit_account_status.dart';
import 'package:flutter_cloud_kit/types/database_scope.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/services/sync/sync_manager_interface.dart';
import 'package:legado_ios/utils/logger.dart';

/// iCloud 同步管理器
///
/// 使用 CloudKit 实现 iOS/macOS 平台的 iCloud 数据同步。
/// 支持以下功能：
/// - 书籍阅读进度同步
/// - 书签同步
/// - 批注同步
/// - 配置同步
class ICloudSyncManager implements SyncManager {
  static const String _tag = 'ICloudSyncManager';

  /// 商店构建使用发布入口传入的容器，非商店构建保留原容器。
  static const String containerId = isStoreRelease
      ? String.fromEnvironment('LEGADO_ICLOUD_CONTAINER_ID')
      : 'iCloud.io.legado.app';

  /// CloudKit 记录类型
  static const String _recordTypeSyncData = 'SyncData';
  static const String _recordTypeManifest = 'SyncManifest';

  /// 偏好设置键
  static const String _lastSyncTimestampKey = 'icloud_last_sync_timestamp';
  static const String _autoSyncEnabledKey = 'icloud_auto_sync_enabled';
  static const String _autoSyncIntervalKey = 'icloud_auto_sync_interval';

  late final FlutterCloudKit _cloudKit;
  final _syncStateController = StreamController<SyncState>.broadcast();

  /// 文件清单：记录已同步文件及其修改时间戳
  Map<String, int> _manifest = {};

  bool _initialized = false;
  bool _isSyncing = false;
  Timer? _autoSyncTimer;

  @override
  Stream<SyncState> get syncStateStream => _syncStateController.stream;

  /// 是否正在同步
  bool get isSyncing => _isSyncing;

  /// 初始化 iCloud 同步管理器
  @override
  Future<void> init() async {
    if (_initialized) return;

    try {
      AppLogger.instance.info('[$_tag] 初始化 iCloud 同步管理器');
      if (containerId.isEmpty) {
        throw StateError('缺少商店构建配置 LEGADO_ICLOUD_CONTAINER_ID');
      }
      _cloudKit = FlutterCloudKit(containerId: containerId);

      // 检查 iCloud 可用性
      final status = await _cloudKit.getAccountStatus();
      if (status != CloudKitAccountStatus.available) {
        AppLogger.instance.warning('[$_tag] iCloud 账户不可用，状态: $status');
      }

      // 加载清单
      await _loadManifest();

      _initialized = true;
      AppLogger.instance.info('[$_tag] iCloud 同步管理器初始化完成');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] iCloud 同步管理器初始化失败', e, stackTrace);
      rethrow;
    }
  }

  /// 检查 iCloud 是否可用
  Future<bool> isICloudAvailable() async {
    try {
      final status = await _cloudKit.getAccountStatus();
      return status == CloudKitAccountStatus.available;
    } catch (e) {
      AppLogger.instance.error('[$_tag] 检查 iCloud 状态失败: $e');
      return false;
    }
  }

  /// 获取 iCloud 账户状态
  Future<CloudKitAccountStatus> getAccountStatus() async {
    try {
      return await _cloudKit.getAccountStatus();
    } catch (e) {
      AppLogger.instance.error('[$_tag] 获取账户状态失败: $e');
      return CloudKitAccountStatus.couldNotDetermine;
    }
  }

  /// 上传文件到 iCloud
  @override
  Future<void> uploadFile(File file, String remotePath) async {
    try {
      AppLogger.instance.debug('[$_tag] 上传文件: $remotePath');

      final recordName = _getRecordName(remotePath);
      final content = await file.readAsString();

      // CloudKit 使用 Map<String, String> 存储数据
      await _cloudKit.saveRecord(
        scope: CloudKitDatabaseScope.private,
        recordType: _recordTypeSyncData,
        record: {
          'path': remotePath,
          'content': content,
          'timestamp': DateTime.now().millisecondsSinceEpoch.toString(),
        },
        recordName: recordName,
      );

      // 更新清单
      _manifest[remotePath] = DateTime.now().millisecondsSinceEpoch;
      await _saveManifest();

      AppLogger.instance.debug('[$_tag] 文件上传成功: $remotePath');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 上传文件失败: $remotePath', e, stackTrace);
      _syncStateController.add(SyncState.error('上传失败: $e'));
      rethrow;
    }
  }

  /// 从 iCloud 下载文件
  @override
  Future<File?> downloadFile(String remotePath, String localPath) async {
    try {
      AppLogger.instance.debug('[$_tag] 下载文件: $remotePath');

      final recordName = _getRecordName(remotePath);
      final record = await _cloudKit.getRecord(
        scope: CloudKitDatabaseScope.private,
        recordName: recordName,
      );

      final content = record.values['content'] as String?;
      if (content == null) {
        AppLogger.instance.warning('[$_tag] 记录内容为空: $remotePath');
        return null;
      }

      final file = File(localPath);
      await file.parent.create(recursive: true);
      await file.writeAsString(content);

      AppLogger.instance.debug('[$_tag] 文件下载成功: $remotePath -> $localPath');
      return file;
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 下载文件失败: $remotePath', e, stackTrace);
      return null;
    }
  }

  /// 列出远程文件
  @override
  Future<List<String>> listFiles(String remotePath) async {
    // 重新加载清单以获取最新数据
    await _loadManifest();

    if (remotePath.isEmpty || remotePath == '/') {
      return _manifest.keys.toList();
    }

    // 过滤出指定路径前缀的文件
    final prefix = remotePath.endsWith('/') ? remotePath : '$remotePath/';
    return _manifest.keys.where((path) => path.startsWith(prefix)).toList();
  }

  /// 删除远程文件
  Future<void> deleteFile(String remotePath) async {
    try {
      AppLogger.instance.debug('[$_tag] 删除文件: $remotePath');

      final recordName = _getRecordName(remotePath);
      await _cloudKit.deleteRecord(
        scope: CloudKitDatabaseScope.private,
        recordName: recordName,
      );

      // 从清单中移除
      _manifest.remove(remotePath);
      await _saveManifest();

      AppLogger.instance.debug('[$_tag] 文件删除成功: $remotePath');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 删除文件失败: $remotePath', e, stackTrace);
      rethrow;
    }
  }

  /// 执行自动同步
  @override
  Future<void> performAutoSync() async {
    if (_isSyncing) {
      AppLogger.instance.warning('[$_tag] 同步正在进行中，跳过');
      return;
    }

    try {
      _isSyncing = true;
      AppLogger.instance.info('[$_tag] 开始自动同步');
      _syncStateController.add(SyncState.syncing('iCloud 同步中...'));

      final prefs = await SharedPreferences.getInstance();
      final lastSyncTimestamp = prefs.getInt(_lastSyncTimestampKey) ?? 0;
      final lastSyncTime = DateTime.fromMillisecondsSinceEpoch(
        lastSyncTimestamp,
      );

      // 获取远程更新的文件
      await _loadManifest();
      final tempDir = await getTemporaryDirectory();

      int downloadedCount = 0;
      int totalCount = _manifest.length;

      for (final entry in _manifest.entries) {
        final remotePath = entry.key;
        final remoteModified = DateTime.fromMillisecondsSinceEpoch(entry.value);

        // 如果远程文件比本地同步时间新，则下载
        if (remoteModified.isAfter(lastSyncTime)) {
          try {
            final localPath =
                '${tempDir.path}/${remotePath.replaceAll('/', '_')}';
            final file = await downloadFile(remotePath, localPath);
            if (file != null) {
              // 处理下载的数据（具体处理逻辑由调用方决定）
              downloadedCount++;
              _syncStateController.add(
                SyncState.syncing(
                  '下载中 ($downloadedCount/$totalCount)...',
                  progress: downloadedCount / totalCount,
                ),
              );
            }
          } catch (e) {
            AppLogger.instance.error('[$_tag] 下载/导入失败: $remotePath', e);
          }
        }
      }

      // 更新最后同步时间
      await prefs.setInt(
        _lastSyncTimestampKey,
        DateTime.now().millisecondsSinceEpoch,
      );

      _syncStateController.add(SyncState.completed(message: 'iCloud 同步完成'));
      AppLogger.instance.info('[$_tag] 自动同步完成，下载 $downloadedCount 个文件');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 自动同步失败', e, stackTrace);
      _syncStateController.add(SyncState.error('同步失败: $e'));
    } finally {
      _isSyncing = false;
    }
  }

  /// 取消同步
  @override
  void cancelSync() {
    // iCloud 同步操作通常是原子的，无法取消单个操作
    // 但可以标记停止后续操作
    _isSyncing = false;
    AppLogger.instance.info('[$_tag] 同步已取消');
  }

  /// 释放资源
  @override
  void dispose() {
    _autoSyncTimer?.cancel();
    _syncStateController.close();
    AppLogger.instance.debug('[$_tag] iCloud 同步管理器已释放');
  }

  // ============ 自动同步配置 ============

  /// 是否启用自动同步
  Future<bool> get isAutoSyncEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoSyncEnabledKey) ?? false;
  }

  /// 设置自动同步开关
  Future<void> setAutoSyncEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoSyncEnabledKey, enabled);

    if (enabled) {
      await _startAutoSync();
    } else {
      _stopAutoSync();
    }

    AppLogger.instance.info('[$_tag] 自动同步 ${enabled ? "已启用" : "已禁用"}');
  }

  /// 获取自动同步间隔（分钟）
  Future<int> get autoSyncInterval async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_autoSyncIntervalKey) ?? 30;
  }

  /// 设置自动同步间隔
  Future<void> setAutoSyncInterval(int minutes) async {
    if (minutes < 5 || minutes > 1440) {
      AppLogger.instance.warning('[$_tag] 无效的同步间隔: $minutes');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_autoSyncIntervalKey, minutes);

    // 重新启动自动同步定时器
    if (await isAutoSyncEnabled) {
      await _startAutoSync();
    }

    AppLogger.instance.info('[$_tag] 自动同步间隔设置为 $minutes 分钟');
  }

  /// 启动自动同步定时器
  Future<void> _startAutoSync() async {
    _stopAutoSync();

    final interval = await autoSyncInterval;
    _autoSyncTimer = Timer.periodic(
      Duration(minutes: interval),
      (_) => performAutoSync(),
    );

    AppLogger.instance.debug('[$_tag] 自动同步定时器已启动，间隔 $interval 分钟');
  }

  /// 停止自动同步定时器
  void _stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
  }

  // ============ 清单管理 ============

  /// 从 iCloud 加载清单
  Future<void> _loadManifest() async {
    try {
      final record = await _cloudKit.getRecord(
        scope: CloudKitDatabaseScope.private,
        recordName: _recordTypeManifest,
      );

      final manifestJson = record.values['data'] as String?;
      if (manifestJson != null) {
        final Map<String, dynamic> decoded = jsonDecode(manifestJson);
        _manifest = decoded.map((key, value) => MapEntry(key, value as int));
        AppLogger.instance.debug('[$_tag] 清单加载成功，共 ${_manifest.length} 条记录');
      }
    } catch (e) {
      // 清单不存在或解析失败时使用空清单
      AppLogger.instance.debug('[$_tag] 清单加载失败，使用空清单: $e');
      _manifest = {};
    }
  }

  /// 保存清单到 iCloud
  Future<void> _saveManifest() async {
    try {
      final manifestJson = jsonEncode(_manifest);
      await _cloudKit.saveRecord(
        scope: CloudKitDatabaseScope.private,
        recordType: _recordTypeManifest,
        record: {
          'data': manifestJson,
          'updatedAt': DateTime.now().millisecondsSinceEpoch.toString(),
        },
        recordName: _recordTypeManifest,
      );
      AppLogger.instance.debug('[$_tag] 清单保存成功');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 清单保存失败', e, stackTrace);
    }
  }

  /// 获取文件的远程修改时间
  DateTime? getFileModifiedTime(String remotePath) {
    final timestamp = _manifest[remotePath];
    if (timestamp != null) {
      return DateTime.fromMillisecondsSinceEpoch(timestamp);
    }
    return null;
  }

  // ============ 辅助方法 ============

  /// 将远程路径转换为 CloudKit 记录名
  ///
  /// CloudKit 记录名必须是有效的标识符（字母开头，只包含字母数字下划线）
  String _getRecordName(String remotePath) {
    // 确保以字母开头，并将非法字符替换为下划线
    final sanitized = remotePath.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
    if (sanitized.isEmpty || !RegExp(r'^[a-zA-Z]').hasMatch(sanitized)) {
      return 'f_$sanitized';
    }
    return sanitized;
  }

  // ============ 高级同步操作 ============

  /// 同步单个数据项
  ///
  /// [key] 数据标识
  /// [data] 要同步的数据（会被序列化为 JSON）
  /// [conflictResolution] 冲突解决策略
  Future<void> syncData({
    required String key,
    required Map<String, dynamic> data,
    ConflictResolution conflictResolution = ConflictResolution.useNewer,
  }) async {
    try {
      AppLogger.instance.debug('[$_tag] 同步数据: $key');

      final recordName = _getRecordName(key);
      final now = DateTime.now().millisecondsSinceEpoch;

      // 检查是否有冲突
      final remoteModified = _manifest[key];
      if (remoteModified != null) {
        // 远程有数据，检查冲突
        final localModified = data['_lastModified'] as int? ?? 0;

        if (remoteModified > localModified) {
          // 远程更新，根据策略处理
          switch (conflictResolution) {
            case ConflictResolution.useLocal:
              // 使用本地数据，继续上传
              break;
            case ConflictResolution.useRemote:
              // 使用远程数据，跳过上传
              AppLogger.instance.debug('[$_tag] 使用远程数据: $key');
              return;
            case ConflictResolution.useNewer:
              // 远程更新，跳过上传
              AppLogger.instance.debug('[$_tag] 远程数据更新，跳过: $key');
              return;
            default:
              // 默认使用本地
              break;
          }
        }
      }

      // 添加时间戳
      data['_lastModified'] = now;

      await _cloudKit.saveRecord(
        scope: CloudKitDatabaseScope.private,
        recordType: _recordTypeSyncData,
        record: {
          'key': key,
          'data': jsonEncode(data),
          'timestamp': now.toString(),
        },
        recordName: recordName,
      );

      // 更新清单
      _manifest[key] = now;
      await _saveManifest();

      AppLogger.instance.debug('[$_tag] 数据同步成功: $key');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 数据同步失败: $key', e, stackTrace);
      rethrow;
    }
  }

  /// 获取同步数据
  ///
  /// [key] 数据标识
  /// 返回解析后的数据，如果不存在返回 null
  Future<Map<String, dynamic>?> getSyncData(String key) async {
    try {
      final recordName = _getRecordName(key);
      final record = await _cloudKit.getRecord(
        scope: CloudKitDatabaseScope.private,
        recordName: recordName,
      );

      final dataJson = record.values['data'] as String?;
      if (dataJson != null) {
        return jsonDecode(dataJson) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      AppLogger.instance.debug('[$_tag] 获取数据失败: $key - $e');
      return null;
    }
  }

  /// 批量同步多个数据项
  Future<void> batchSync({
    required Map<String, Map<String, dynamic>> items,
    ConflictResolution conflictResolution = ConflictResolution.useNewer,
    void Function(int current, int total)? onProgress,
  }) async {
    int current = 0;
    final total = items.length;

    for (final entry in items.entries) {
      await syncData(
        key: entry.key,
        data: entry.value,
        conflictResolution: conflictResolution,
      );
      current++;
      onProgress?.call(current, total);
    }
  }

  /// 获取所有同步数据的键列表
  Future<List<String>> getAllSyncKeys() async {
    await _loadManifest();
    return _manifest.keys.toList();
  }

  /// 清除所有同步数据
  Future<void> clearAllSyncData() async {
    try {
      AppLogger.instance.info('[$_tag] 清除所有同步数据');

      for (final key in _manifest.keys.toList()) {
        try {
          await deleteFile(key);
        } catch (e) {
          AppLogger.instance.warning('[$_tag] 删除失败: $key - $e');
        }
      }

      _manifest.clear();
      await _saveManifest();

      AppLogger.instance.info('[$_tag] 所有同步数据已清除');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] 清除同步数据失败', e, stackTrace);
      rethrow;
    }
  }
}
