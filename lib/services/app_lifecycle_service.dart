import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/analytics/book_source_analytics.dart';
import 'package:legado_ios/services/book_source_health_monitor.dart';

/// Service for managing application lifecycle events
///
/// This service wraps Flutter's WidgetsBindingObserver to provide
/// a stream-based API for lifecycle events, making it easier to
/// integrate with provider-based state management.
class AppLifecycleService with WidgetsBindingObserver {
  AppLifecycleService({BackupService? backupService})
    : _backupService = backupService ?? BackupService();

  static const String _tag = 'AppLifecycleService';

  final StreamController<AppLifecycleState> _lifecycleController =
      StreamController<AppLifecycleState>.broadcast();

  AppLifecycleState? _currentState;

  final BackupService _backupService;
  bool _isAutoBackupRunning = false;
  bool _resumeCheckPending = false;

  /// Stream of lifecycle state changes
  Stream<AppLifecycleState> get lifecycleStream => _lifecycleController.stream;

  /// Current lifecycle state
  AppLifecycleState? get currentState => _currentState;

  /// Initialize the lifecycle service
  ///
  /// This registers the observer with WidgetsBinding.
  /// Call this once at app startup.
  void initialize() {
    WidgetsBinding.instance.addObserver(this);
    _currentState = WidgetsBinding.instance.lifecycleState;
    AppLogger.instance.debug(
      '[$_tag] Lifecycle service initialized, current state: $_currentState',
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLogger.instance.debug('[$_tag] Lifecycle state changed: $state');
    _currentState = state;
    _lifecycleController.add(state);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(BookSourceAnalytics().flush());
      unawaited(BookSourceHealthMonitor().flush());
    }

    // Returning to the foreground catches checks interrupted by iOS suspension.
    if (state == AppLifecycleState.resumed && _isAutoBackupRunning) {
      _resumeCheckPending = true;
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.resumed) {
      unawaited(_triggerAutoBackupIfNeeded());
    }
  }

  /// 触发自动备份（如果需要）
  Future<void> _triggerAutoBackupIfNeeded() async {
    if (_isAutoBackupRunning) {
      return;
    }

    _isAutoBackupRunning = true;
    try {
      do {
        _resumeCheckPending = false;
        try {
          if (await _backupService.shouldAutoBackup()) {
            AppLogger.instance.info('[$_tag] 开始执行自动备份...');
            final backupPath = await _backupService.performAutoBackup();
            if (backupPath != null) {
              AppLogger.instance.info('[$_tag] 自动备份完成: $backupPath');
            }
          }
        } catch (e) {
          AppLogger.instance.error('[$_tag] 自动备份失败', e);
        }
      } while (_resumeCheckPending);
    } finally {
      _isAutoBackupRunning = false;
    }
  }

  /// 手动触发自动备份检查
  Future<void> triggerAutoBackup() async {
    await _triggerAutoBackupIfNeeded();
  }

  /// Dispose the lifecycle service
  ///
  /// This removes the observer and closes the stream controller.
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resumeCheckPending = false;
    _lifecycleController.close();
    AppLogger.instance.debug('[$_tag] Lifecycle service disposed');
  }
}
