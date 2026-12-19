import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/services/notification_service.dart';
import 'package:legado_ios/services/rss/rss_auto_refresh_scheduler.dart';
import 'package:legado_ios/services/rss/rss_notification_manager.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 自动刷新设置页面
class RssAutoRefreshSettingsPage extends StatefulWidget {
  const RssAutoRefreshSettingsPage({super.key});

  @override
  State<RssAutoRefreshSettingsPage> createState() =>
      _RssAutoRefreshSettingsPageState();
}

class _RssAutoRefreshSettingsPageState extends State<RssAutoRefreshSettingsPage>
    with WidgetsBindingObserver {
  bool _autoRefreshEnabled = false;
  Duration _refreshInterval = RssAutoRefreshScheduler.defaultInterval;
  final _notifications = NotificationService();
  bool _notificationOptIn = false;
  bool _notificationPermission = false;
  int _permissionQuery = 0;
  bool _updatingNotification = false;
  bool _updatingRefresh = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_isLoading &&
        !_updatingNotification &&
        _notificationOptIn) {
      _refreshNotificationPermission();
    }
  }

  Future<bool> _readNotificationPermission() async {
    try {
      return await _notifications.hasPermission();
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssAutoRefreshSettings] 查询通知权限失败',
        e,
        stackTrace,
      );
      return false;
    }
  }

  Future<void> _refreshNotificationPermission() async {
    final query = ++_permissionQuery;
    final permitted = await _readNotificationPermission();
    if (mounted && query == _permissionQuery) {
      setState(() => _notificationPermission = permitted);
    }
  }

  /// 加载设置
  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final autoRefreshEnabled = RssAutoRefreshScheduler.enabledPreference(
        prefs,
      );
      final interval = RssAutoRefreshScheduler.intervalPreference(prefs);
      final optedIn = RssNotificationManager.optedIn(prefs);
      final permitted = optedIn && await _readNotificationPermission();

      if (!mounted) return;
      setState(() {
        _autoRefreshEnabled = autoRefreshEnabled;
        _notificationOptIn = optedIn;
        _notificationPermission = permitted;
        _refreshInterval = interval;
        _isLoading = false;
      });
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssAutoRefreshSettings] 加载设置失败',
        e,
        stackTrace,
      );
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _toggleNotification(bool value) async {
    if (_updatingNotification ||
        _updatingRefresh ||
        (value && !_autoRefreshEnabled) ||
        value == _notificationOptIn) {
      return;
    }
    setState(() => _updatingNotification = true);
    ++_permissionQuery;
    try {
      await RssNotificationManager.setOptIn(value);
      final permitted = value && await _readNotificationPermission();
      if (!mounted) return;
      setState(() {
        _notificationOptIn = value;
        _notificationPermission = permitted;
      });
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssAutoRefreshSettings] 更新通知设置失败',
        e,
        stackTrace,
      );
      _showMessage('操作失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _updatingNotification = false);
    }
  }

  Future<void> _requestNotificationPermission() async {
    if (_updatingNotification || _updatingRefresh || !_notificationOptIn) {
      return;
    }
    setState(() => _updatingNotification = true);
    ++_permissionQuery;
    try {
      final permitted = await _notifications.requestPermissions();
      if (!mounted) return;
      setState(() => _notificationPermission = permitted);
      if (!permitted) _showMessage('未获得通知权限，可前往系统设置开启');
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssAutoRefreshSettings] 请求通知权限失败',
        e,
        stackTrace,
      );
      _showMessage('无法申请通知权限，请稍后重试');
    } finally {
      if (mounted) setState(() => _updatingNotification = false);
    }
  }

  Future<void> _openNotificationSettings() async {
    if (_updatingNotification || _updatingRefresh || !_notificationOptIn) {
      return;
    }
    setState(() => _updatingNotification = true);
    try {
      if (!await openAppSettings()) {
        _showMessage('无法打开系统设置');
      } else if (mounted) {
        await _refreshNotificationPermission();
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssAutoRefreshSettings] 打开系统设置失败',
        e,
        stackTrace,
      );
      _showMessage('无法打开系统设置');
    } finally {
      if (mounted) setState(() => _updatingNotification = false);
    }
  }

  Future<void> _toggleAutoRefresh(bool value) async {
    if (_updatingRefresh ||
        _updatingNotification ||
        value == _autoRefreshEnabled) {
      return;
    }
    await _updateRefresh(() async {
      await RssAutoRefreshScheduler.setEnabled(value);
      if (!mounted) return;
      setState(() => _autoRefreshEnabled = value);
      _showMessage(value ? '已启用自动刷新' : '已关闭自动刷新');
    });
  }

  Future<void> _setRefreshInterval(Duration interval) async {
    if (!mounted ||
        !_autoRefreshEnabled ||
        _updatingRefresh ||
        _updatingNotification ||
        interval == _refreshInterval) {
      return;
    }
    await _updateRefresh(() async {
      await RssAutoRefreshScheduler.setInterval(interval);
      if (!mounted) return;
      setState(() => _refreshInterval = interval);
      _showMessage('刷新间隔已更新为 ${_formatDuration(interval)}');
    });
  }

  Future<void> _updateRefresh(Future<void> Function() update) async {
    setState(() => _updatingRefresh = true);
    try {
      await update();
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssAutoRefreshSettings] 更新自动刷新设置失败',
        e,
        stackTrace,
      );
      _showMessage(
        e is PlatformException && e.code == 'rss_schedule_failed'
            ? '无法调度自动刷新，请检查系统设置后重试'
            : '操作失败，请稍后重试',
      );
    } finally {
      if (mounted) setState(() => _updatingRefresh = false);
    }
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;

    if (hours > 0 && minutes > 0) {
      return '$hours 小时 $minutes 分钟';
    } else if (hours > 0) {
      return '$hours 小时';
    } else {
      return '$minutes 分钟';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text('自动刷新设置'),
      ),
      body: ListView(
        children: [
          // 自动刷新开关
          SwitchListTile(
            title: const Text('自动刷新'),
            subtitle: const Text('后台定期检查新文章'),
            value: _autoRefreshEnabled,
            onChanged: _updatingRefresh || _updatingNotification
                ? null
                : _toggleAutoRefresh,
          ),
          const Divider(),

          // 刷新间隔
          ListTile(
            title: const Text('刷新间隔'),
            subtitle: Text(_formatDuration(_refreshInterval)),
            enabled: _autoRefreshEnabled && !_updatingRefresh,
            trailing: const Icon(Icons.chevron_right),
            onTap: _autoRefreshEnabled && !_updatingRefresh
                ? _showIntervalPicker
                : null,
          ),
          const Divider(),

          // 推送通知
          SwitchListTile(
            title: const Text('新文章通知'),
            subtitle: Text(
              _notificationOptIn &&
                      !_notificationPermission &&
                      _notifications.supportsNotificationPermissions
                  ? '系统通知权限未开启'
                  : '发现新文章时推送通知',
            ),
            value: _notificationOptIn,
            onChanged:
                (_autoRefreshEnabled || _notificationOptIn) &&
                    !_updatingRefresh &&
                    !_updatingNotification &&
                    _notifications.supportsNotificationPermissions
                ? _toggleNotification
                : null,
          ),
          const Divider(),

          if (_notificationOptIn &&
              !_notificationPermission &&
              _notifications.supportsNotificationPermissions) ...[
            ListTile(
              title: const Text('申请通知权限'),
              onTap: _updatingNotification || _updatingRefresh
                  ? null
                  : _requestNotificationPermission,
            ),
            ListTile(
              title: const Text('打开系统设置'),
              subtitle: const Text('如果已拒绝授权，请在系统设置中允许本应用发送通知'),
              onTap: _updatingNotification || _updatingRefresh
                  ? null
                  : _openNotificationSettings,
            ),
            const Divider(),
          ],

          // 帮助说明
          Padding(
            padding: const EdgeInsets.all(16),
            child: Builder(
              builder: (context) {
                final scheme = Theme.of(context).colorScheme;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 20,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '使用说明',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text('• 自动刷新在后台运行，无需打开应用'),
                      const Text('• 最小刷新间隔为 15 分钟'),
                      const Text('• 需要保持网络连接'),
                      const Text('• iOS 系统可能会限制后台频率'),
                      const SizedBox(height: 8),
                      Text(
                        '💡 为节省电量，建议设置较长的刷新间隔',
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 显示间隔选择器
  Future<void> _showIntervalPicker() async {
    final intervals = [
      const Duration(minutes: 15),
      const Duration(minutes: 30),
      const Duration(hours: 1),
      const Duration(hours: 2),
      const Duration(hours: 6),
      const Duration(hours: 12),
      const Duration(hours: 24),
    ];

    final selected = await showDialog<Duration>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择刷新间隔'),
        children: [
          RadioGroup<Duration>(
            groupValue: _refreshInterval,
            onChanged: (value) {
              if (value == null) return;
              Navigator.pop(context, value);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: intervals.map((interval) {
                final isSelected = interval == _refreshInterval;
                return RadioListTile<Duration>(
                  title: Text(_formatDuration(interval)),
                  value: interval,
                  selected: isSelected,
                );
              }).toList(),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
        ],
      ),
    );

    if (selected != null) {
      await _setRefreshInterval(selected);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
