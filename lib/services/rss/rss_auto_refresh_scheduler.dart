import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/rss/rss_refresh_service.dart';
import 'package:legado_ios/services/rss/rss_notification_manager.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 自动刷新调度器
///
/// Android 使用 Workmanager；iOS 通过原生 BGTaskScheduler 调度。
class RssAutoRefreshScheduler {
  static const String taskName = 'rss_auto_refresh';
  static const _iosChannel = MethodChannel('legado/rss_background');
  static bool get _usesIosScheduler =>
      defaultTargetPlatform == TargetPlatform.iOS;
  static const String uniqueName = 'rss_auto_refresh_periodic';

  static const String _prefsKeyScheduled = 'rss_auto_refresh_scheduled';
  static const String _prefsKeyEnabled = 'rss_auto_refresh_enabled';
  static const String _prefsKeyInterval = 'rss_auto_refresh_interval';
  static const Duration defaultInterval = Duration(hours: 2);
  static const Duration _minimumInterval = Duration(minutes: 15);

  @visibleForTesting
  static bool? debugSupportOverride;

  /// workmanager 仅支持 Android 和 iOS
  /// macOS/Windows/Linux 桌面平台暂不支持后台任务
  static bool get isSupported {
    if (kIsWeb) return false;
    return debugSupportOverride ?? (Platform.isAndroid || _usesIosScheduler);
  }

  static String get _platformName => kIsWeb ? 'web' : Platform.operatingSystem;

  /// 初始化后台任务调度器
  static Future<void> initialize() async {
    if (!isSupported) {
      AppLogger.instance.info(
        '[RssAutoRefresh] 当前平台 ($_platformName) 不支持后台任务，跳过初始化',
      );
      return;
    }
    if (!_usesIosScheduler) {
      await Workmanager().initialize(_callbackDispatcher);
      AppLogger.instance.info('[RssAutoRefresh] 后台任务调度器已初始化');
    }
  }

  static bool enabledPreference(SharedPreferences prefs) =>
      prefs.getBool(_prefsKeyEnabled) ?? false;

  static Duration intervalPreference(SharedPreferences prefs) => _clampInterval(
    Duration(
      minutes: prefs.getInt(_prefsKeyInterval) ?? defaultInterval.inMinutes,
    ),
  );

  static Duration _clampInterval(Duration interval) =>
      interval < _minimumInterval ? _minimumInterval : interval;

  static Future<void> setEnabled(bool enabled) =>
      _updateSettings(enabled: enabled);

  static Future<void> setInterval(Duration interval) => _updateSettings(
    interval: _clampInterval(Duration(minutes: interval.inMinutes)),
  );

  static Future<void> _updateSettings({
    bool? enabled,
    Duration? interval,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final previousEnabled = enabledPreference(prefs);
    final previousInterval = intervalPreference(prefs);
    final previousMarker = prefs.getBool(_prefsKeyScheduled);
    final nextEnabled = enabled ?? previousEnabled;
    final nextInterval = interval ?? previousInterval;
    final supported = isSupported;
    final updateSchedule = supported && (enabled != null || nextEnabled);
    var markerWritten = false;
    var scheduleApplied = false;

    try {
      if (updateSchedule) {
        await _applySchedule(nextEnabled, nextInterval);
        scheduleApplied = true;
        if (previousMarker != nextEnabled) {
          if (!await prefs.setBool(_prefsKeyScheduled, nextEnabled)) {
            throw StateError('Could not save RSS schedule status');
          }
          markerWritten = true;
        }
      }
      final saved = enabled != null
          ? await prefs.setBool(_prefsKeyEnabled, enabled)
          : await prefs.setInt(_prefsKeyInterval, nextInterval.inMinutes);
      if (!saved) throw StateError('Could not save RSS auto-refresh settings');
    } catch (_) {
      if (scheduleApplied) {
        try {
          await _applySchedule(previousEnabled, previousInterval);
        } catch (e, stackTrace) {
          AppLogger.instance.error('[RssAutoRefresh] 恢复定时任务失败', e, stackTrace);
        }
      }
      try {
        if (markerWritten) {
          final restored = previousMarker == null
              ? await prefs.remove(_prefsKeyScheduled)
              : await prefs.setBool(_prefsKeyScheduled, previousMarker);
          if (!restored) {
            throw StateError('Could not restore RSS schedule status');
          }
        }
      } catch (e, stackTrace) {
        AppLogger.instance.error('[RssAutoRefresh] 恢复任务状态失败', e, stackTrace);
      }
      try {
        // SharedPreferences updates its Dart cache even when the write fails.
        await prefs.reload();
      } catch (e, stackTrace) {
        AppLogger.instance.error('[RssAutoRefresh] 重新加载刷新设置失败', e, stackTrace);
      }
      rethrow;
    }
  }

  static Future<void> _applySchedule(bool enabled, Duration interval) async {
    if (_usesIosScheduler) {
      await _iosChannel.invokeMethod<void>('apply', {
        'enabled': enabled,
        'minutes': interval.inMinutes,
      });
      return;
    }
    if (!enabled) {
      await Workmanager().cancelByUniqueName(uniqueName);
      return;
    }

    await Workmanager().registerPeriodicTask(
      uniqueName,
      taskName,
      frequency: interval,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
    );
  }

  /// 检查是否已注册
  ///
  /// 通过 SharedPreferences 读取最近一次提交的状态。
  /// 桌面平台始终返回 false（不支持后台任务）
  static Future<bool> isScheduled() async {
    if (!isSupported) return false;

    final prefs = await SharedPreferences.getInstance();
    if (_usesIosScheduler) await prefs.reload();
    return prefs.getBool(_prefsKeyScheduled) ?? false;
  }
}

/// 后台任务回调分发器
///
/// 注意：此函数在独立的 isolate 中运行，无法访问 UI 和 Provider。
@pragma('vm:entry-point')
void _callbackDispatcher() {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();

  Workmanager().executeTask(
    (task, _) async =>
        task == RssAutoRefreshScheduler.taskName &&
        await _runScheduledRefresh(),
  );
}

/// Entry point for the headless Flutter engine launched by iOS.
@pragma('vm:entry-point')
Future<void> rssBackgroundRefresh() async {
  WidgetsFlutterBinding.ensureInitialized();
  final success = await _runScheduledRefresh();
  await RssAutoRefreshScheduler._iosChannel.invokeMethod<void>(
    'complete',
    success,
  );
}

Future<bool> _runScheduledRefresh() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (RssAutoRefreshScheduler.enabledPreference(prefs)) {
      await _performAutoRefresh();
    }
    return true;
  } catch (e, stackTrace) {
    AppLogger.instance.error('[RssAutoRefresh] 后台任务失败', e, stackTrace);
    return false;
  }
}

/// 执行自动刷新
Future<void> _performAutoRefresh() async {
  await DatabaseService.instance.database;
  final sources = await RssSourceRepository.instance.getEnabledSources();
  if (sources.isEmpty) return;

  AppLogger.instance.info('[RssAutoRefresh] 开始刷新 ${sources.length} 个源');
  final refreshManager = RssRefreshManager();
  int totalNewArticles = 0;
  int successCount = 0;
  int failCount = 0;

  // 后台任务时长受限，逐个刷新源，避免并发过高。
  for (final source in sources) {
    try {
      final task = await refreshManager.enqueue(source.sourceUrl, force: true);
      final result = await task.future;
      totalNewArticles += result.inserted;
      successCount++;
      AppLogger.instance.debug(
        '[RssAutoRefresh] ${source.sourceName} 刷新成功，新增文章: ${result.inserted}（拉取: ${result.fetched}，更新: ${result.updated}）',
      );
    } catch (e, stackTrace) {
      failCount++;
      AppLogger.instance.error(
        '[RssAutoRefresh] ${source.sourceName} 刷新失败',
        e,
        stackTrace,
      );
    }
  }

  AppLogger.instance.info(
    '[RssAutoRefresh] 刷新完成，成功: $successCount, 失败: $failCount, 新文章: $totalNewArticles',
  );
  if (totalNewArticles > 0) {
    await RssNotificationManager.showNewArticlesNotification(totalNewArticles);
  }
}
