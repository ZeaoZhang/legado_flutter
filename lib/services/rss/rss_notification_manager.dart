import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/services/notification_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 通知管理器
///
/// 统一封装 RSS 相关通知逻辑，便于在前台/后台复用。
class RssNotificationManager {
  static const String _prefsKeyNotificationEnabled = 'rss_notification_enabled';

  static bool optedIn(SharedPreferences prefs) =>
      prefs.getBool(_prefsKeyNotificationEnabled) ?? true;

  static Future<void> setOptIn(bool optedIn) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      if (!await prefs.setBool(_prefsKeyNotificationEnabled, optedIn)) {
        throw StateError('Could not save RSS notification preference');
      }
    } catch (_) {
      // A rejected write still updates the legacy SharedPreferences cache.
      await prefs.reload();
      rethrow;
    }
  }

  /// 展示“发现新文章”的通知
  static Future<void> showNewArticlesNotification(int newArticleCount) async {
    if (newArticleCount <= 0) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!optedIn(prefs)) {
        if (kDebugMode) {
          AppLogger.instance.debug('[RssAutoRefresh] 通知已关闭，跳过发送');
        }
        return;
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssAutoRefresh] 读取通知设置失败', e, stackTrace);
      return;
    }

    final notificationService = NotificationService();
    try {
      if (!await notificationService.hasPermission()) return;
      // 在后台 isolate 中也可能调用，因此这里主动初始化一次以提升鲁棒性。
      await notificationService.init();
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssAutoRefresh] 初始化通知服务失败', e, stackTrace);
      return;
    }

    final String title = 'RSS 有新文章';
    final String body = '发现 $newArticleCount 篇新文章';

    try {
      await notificationService.showNotification(
        id: DateTime.now().millisecondsSinceEpoch % 100000,
        title: title,
        body: body,
        payload: 'rss_auto_refresh',
      );

      if (kDebugMode) {
        AppLogger.instance.debug('[RssAutoRefresh] 通知已发送：$body');
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssAutoRefresh] 发送通知失败', e, stackTrace);
    }
  }
}
