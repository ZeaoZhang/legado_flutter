import 'dart:async';
import 'package:synchronized/synchronized.dart';
import 'package:flutter/widgets.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';
import 'package:legado_ios/models/sync/sync_conflict.dart';
import 'package:legado_ios/models/sync/sync_package.dart' show SyncResult;
import 'package:legado_ios/models/sync/sync_log_entry.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/services/sync/webdav_sync_manager.dart';
import 'package:legado_ios/services/state_persistence_service.dart';
import 'package:legado_ios/utils/logger.dart';

import 'package:legado_ios/models/sync/sync_method.dart';
import 'package:legado_ios/services/sync/sync_manager_interface.dart';
import 'package:legado_ios/services/sync/reading_progress_sync_service.dart';
import 'package:legado_ios/services/sync/bookmark_sync_service.dart';
import 'package:legado_ios/services/sync/annotation_sync_service.dart';
import 'package:legado_ios/services/sync/config_sync_service.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/services/sync/incremental_sync_service.dart'
    hide SyncResult;
import 'package:legado_ios/services/sync/conflict_resolution_service.dart';
import 'package:legado_ios/services/sync/sync_log_service.dart';
import 'package:legado_ios/services/sync/sync_queue_service.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/text_annotation_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// Coordinates manual and foreground automatic data synchronization.
class SyncProvider extends ChangeNotifier with WidgetsBindingObserver {
  static const String _tag = 'SyncProvider';
  static const String _stateKey = 'sync_config';

  final WebDavSyncManager _webDavSyncManager;
  final StatePersistenceService _persistenceService;
  final ReadingProgressSyncService _readingProgressSyncService;
  final BookmarkSyncService _bookmarkSyncService;
  final AnnotationSyncService _annotationSyncService;
  final ConfigSyncService _configSyncService;
  final Future<List<ConnectivityResult>> Function() _checkConnectivity;
  final DateTime Function() _now;
  Timer? _timer;
  bool _foreground = true;
  int _preflightGeneration = 0;
  bool _observing = false;
  bool _disposed = false;
  Future<void>? _initialization;
  DateTime? _lastAutoAttempt;
  final _stageResults = <String, SyncResult>{};
  final _failedStages = <String>{};
  bool _draining = false;

  bool get syncBusy => _isSyncing || _draining;
  Map<String, SyncResult> get stageResults => Map.unmodifiable(_stageResults);
  DateTime? get lastAutoSync => _lastAutoSuccess;
  DateTime? _lastAutoSuccess;

  // Sync state
  bool _isSyncing = false;
  String? _syncMessage;
  double _syncProgress = 0.0;
  bool _lastSyncSuccess = false;
  DateTime? _lastSyncTime;
  DateTime? _lastSuccessfulSyncTime;
  Object? _manualSyncRun;
  String? _error;

  // Configuration
  SyncMethod _syncMethod = SyncMethod.none;
  bool _autoSyncEnabled = false;
  int _autoSyncInterval = 30; // minutes
  bool _syncOnlyOnWifi = true;
  ConflictResolution _defaultConflictResolution = ConflictResolution.useLocal;

  // Cached data
  List<SyncLogEntry> _recentLogs = [];
  List<SyncConflict> _pendingConflicts = [];

  // Stream subscriptions
  StreamSubscription? _syncStateSubscription;

  SyncProvider({
    Future<List<ConnectivityResult>> Function()? checkConnectivity,
    DateTime Function()? now,
    WebDavSyncManager? webDavSyncManager,
    StatePersistenceService? persistenceService,
    ReadingProgressSyncService? readingProgressSyncService,
    BookmarkSyncService? bookmarkSyncService,
    AnnotationSyncService? annotationSyncService,
    ConfigSyncService? configSyncService,
    WebDavService? webDavService,
    IncrementalSyncService? incrementalSyncService,
    ConflictResolutionService? conflictResolutionService,
    SyncLogService? syncLogService,
    SyncQueueService? syncQueueService,
    BookRepository? bookRepository,
    BookmarkRepository? bookmarkRepository,
    TextAnnotationRepository? textAnnotationRepository,
  }) : _checkConnectivity =
           checkConnectivity ?? Connectivity().checkConnectivity,
       _now = now ?? DateTime.now,
       _webDavSyncManager =
           webDavSyncManager ??
           WebDavSyncManager(
             webDavService: webDavService ?? WebDavService(),
             incrementalSync: incrementalSyncService,
             conflictService: conflictResolutionService,
             logService: syncLogService,
             queueService: syncQueueService,
           ),
       _persistenceService =
           persistenceService ?? StatePersistenceService.instance,
       _readingProgressSyncService =
           readingProgressSyncService ??
           ReadingProgressSyncService(
             webDavService:
                 webDavSyncManager?.webDavService ??
                 webDavService ??
                 WebDavService(),
             bookRepository:
                 bookRepository ??
                 BookRepository(databaseService: DatabaseService.instance),
           ),
       _bookmarkSyncService =
           bookmarkSyncService ??
           BookmarkSyncService(
             bookRepository: bookRepository,
             webDavService:
                 webDavSyncManager?.webDavService ??
                 webDavService ??
                 WebDavService(),
             bookmarkRepository:
                 bookmarkRepository ??
                 BookmarkRepository(
                   databaseService: DatabaseService.instance,
                   bookRepository:
                       bookRepository ??
                       BookRepository(
                         databaseService: DatabaseService.instance,
                       ),
                 ),
           ),
       _annotationSyncService =
           annotationSyncService ??
           AnnotationSyncService(
             bookRepository: bookRepository,
             webDavService:
                 webDavSyncManager?.webDavService ??
                 webDavService ??
                 WebDavService(),
             annotationRepository:
                 textAnnotationRepository ??
                 TextAnnotationRepository(
                   databaseService: DatabaseService.instance,
                 ),
           ),
       _configSyncService =
           configSyncService ??
           ConfigSyncService(
             webDavService:
                 webDavSyncManager?.webDavService ??
                 webDavService ??
                 WebDavService(),
           );

  // Getters
  bool get isSyncing => _isSyncing;
  String? get syncMessage => _syncMessage;
  double get syncProgress => _syncProgress;
  bool get lastSyncSuccess => _lastSyncSuccess;
  DateTime? get lastSyncTime => _lastSyncTime;
  DateTime? get lastSuccessfulSyncTime => _lastSuccessfulSyncTime;
  String? get error => _error;
  bool get hasError => _error != null;

  // Configuration getters
  SyncMethod get syncMethod => _syncMethod;
  bool get autoSyncEnabled => _autoSyncEnabled;
  int get autoSyncInterval => _autoSyncInterval;
  bool get syncOnlyOnWifi => _syncOnlyOnWifi;
  ConflictResolution get defaultConflictResolution =>
      _defaultConflictResolution;

  // Data getters
  List<SyncLogEntry> get recentLogs => List.unmodifiable(_recentLogs);
  List<SyncConflict> get pendingConflicts =>
      List.unmodifiable(_pendingConflicts);
  bool get hasPendingConflicts => _pendingConflicts.isNotEmpty;

  WebDavService get webDavService => _webDavSyncManager.webDavService;
  SyncLogService get logService => _webDavSyncManager.logService;

  /// Initialize sync provider
  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      AppLogger.instance.debug('[$_tag] Initializing sync provider');

      // Initialize sync managers
      await _webDavSyncManager.init();

      // Initialize config sync service
      await _configSyncService.init();

      // Load persisted configuration
      await _loadPersistedConfig();
      if (_disposed) return;

      // Setup sync state listener
      _setupSyncStateListener();

      // Load initial data
      await _loadRecentLogs();
      await _loadPendingConflicts();
      if (_disposed) return;
      final binding = WidgetsBinding.instance;
      _foreground =
          binding.lifecycleState == null ||
          binding.lifecycleState == AppLifecycleState.resumed;
      binding.addObserver(this);
      _observing = true;
      _webDavSyncManager.autoSyncRunner = runAutoSyncIfDue;
      _scheduleAutoSync();
      notifyListeners();
      unawaited(runAutoSyncIfDue());

      AppLogger.instance.info('[$_tag] Sync provider initialized');
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to initialize sync provider',
        e,
        stackTrace,
      );
      _setError('Failed to initialize sync: $e');
    }
  }

  /// Load persisted configuration
  Future<void> _loadPersistedConfig() async {
    try {
      final stored = await _persistenceService.loadState<Map<String, dynamic>>(
        _stateKey,
      );
      final legacy = await WebDavSyncManager.loadLegacyPreferences();
      final missing = legacy.entries.where(
        (entry) => !(stored?.containsKey(entry.key) ?? false),
      );
      final migrated = missing.isNotEmpty;
      final config = migrated
          ? <String, dynamic>{
              ...?stored,
              for (final entry in missing) entry.key: entry.value,
            }
          : stored;

      if (config != null) {
        // Load sync method with bounds checking
        final syncMethodIndex = config['syncMethod'] as int? ?? 0;
        _syncMethod =
            syncMethodIndex >= 0 && syncMethodIndex < SyncMethod.values.length
            ? SyncMethod.values[syncMethodIndex]
            : SyncMethod.none;

        _autoSyncEnabled = config['autoSyncEnabled'] as bool? ?? false;
        _autoSyncInterval = config['autoSyncInterval'] as int? ?? 30;
        _syncOnlyOnWifi = config['syncOnlyOnWifi'] as bool? ?? true;

        // Load conflict resolution with bounds checking
        final resolutionIndex = config['defaultConflictResolution'] as int?;
        if (resolutionIndex != null &&
            resolutionIndex >= 0 &&
            resolutionIndex < ConflictResolution.values.length) {
          _defaultConflictResolution =
              ConflictResolution.values[resolutionIndex];
        }

        final lastSyncMillis = config['lastSyncTime'] as int?;
        if (lastSyncMillis != null) {
          _lastSyncTime = DateTime.fromMillisecondsSinceEpoch(lastSyncMillis);
        }

        _lastSyncSuccess = config['lastSyncSuccess'] as bool? ?? false;
        final lastSuccessfulMillis = config['lastSuccessfulSyncTime'] as int?;
        _lastSuccessfulSyncTime = lastSuccessfulMillis != null
            ? DateTime.fromMillisecondsSinceEpoch(lastSuccessfulMillis)
            : (_lastSyncSuccess ? _lastSyncTime : null);
        final lastAutoMillis = config['lastAutoSync'] as int?;
        if (lastAutoMillis != null) {
          _lastAutoSuccess = DateTime.fromMillisecondsSinceEpoch(
            lastAutoMillis,
          );
        }
        final failures = config['failedStages'];
        if (failures is Map<String, dynamic>) {
          for (final name in const ['阅读进度', '书签', '批注', '应用配置']) {
            if (failures[name] case final String error) {
              _failedStages.add(name);
              _stageResults[name] = SyncResult.failure(error);
            }
          }
          if (_failedStages.isNotEmpty) {
            _error = _failedStages
                .map((name) => '$name：${_stageResults[name]!.error}')
                .join('\n');
          }
        }

        AppLogger.instance.debug(
          '[$_tag] Loaded persisted config - Method: $_syncMethod, Auto: $_autoSyncEnabled, Interval: $_autoSyncInterval',
        );
      }
      if (migrated && config != null && !_disposed) {
        await _persistenceService.saveState(_stateKey, config);
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to load persisted config',
        e,
        stackTrace,
      );
    }
  }

  // User changes and the result of an in-flight sync share one document.
  // Build it inside the lock so a delayed result cannot undo a newer choice.
  final _configWrites = Lock();

  Future<bool> _persistConfig({
    String? key,
    Object? value,
    VoidCallback? apply,
  }) => _configWrites.synchronized(() async {
    try {
      if (key != null && !_observing) await _initialization;
      final config = <String, dynamic>{
        'syncMethod': _syncMethod.index,
        'autoSyncEnabled': _autoSyncEnabled,
        'autoSyncInterval': _autoSyncInterval,
        'syncOnlyOnWifi': _syncOnlyOnWifi,
        'defaultConflictResolution': _defaultConflictResolution.index,
        'lastSyncTime': _lastSyncTime?.millisecondsSinceEpoch,
        'lastSuccessfulSyncTime':
            _lastSuccessfulSyncTime?.millisecondsSinceEpoch,
        'lastSyncSuccess': _lastSyncSuccess,
        'lastAutoSync': _lastAutoSuccess?.millisecondsSinceEpoch,
        'failedStages': {
          for (final name in _failedStages)
            name: _stageResults[name]?.error ?? '同步失败',
        },
      };

      if (key != null) {
        if (config[key] == value) return true;
        config[key] = value;
        if (key == 'syncMethod') config['failedStages'] = <String, String>{};
      }
      if (!await _persistenceService.saveState(_stateKey, config)) return false;
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to persist config',
        e,
        stackTrace,
      );
      return false;
    }
    if (apply != null && !_disposed) {
      apply();
      notifyListeners();
    }
    return true;
  });

  /// Setup sync state listener
  void _setupSyncStateListener() {
    _syncStateSubscription?.cancel(); // Cancel previous subscription

    SyncManager currentManager;
    if (_syncMethod == SyncMethod.webdav) {
      currentManager = _webDavSyncManager;
    } else {
      return; // No sync method selected
    }

    _syncStateSubscription = currentManager.syncStateStream.listen(
      (state) {
        AppLogger.instance.debug('[$_tag] Sync state changed: ${state.type}');

        if (_draining && state.type != SyncStateType.conflict) {
          return;
        }

        switch (state.type) {
          case SyncStateType.idle:
            _isSyncing = false;
            _syncMessage = null;
            _syncProgress = 0.0;
            break;

          case SyncStateType.syncing:
            _isSyncing = true;
            _syncMessage = state.message;
            _syncProgress = state.progress ?? 0.0;
            break;

          case SyncStateType.success:
          case SyncStateType.completed:
            _isSyncing = false;
            _lastSyncSuccess = true;
            _lastSyncTime = DateTime.now();
            _lastSuccessfulSyncTime = _lastSyncTime;
            _syncMessage = state.message ?? 'Sync completed successfully';
            _persistConfig();
            _loadRecentLogs();
            break;

          case SyncStateType.error:
          case SyncStateType.failed:
            _isSyncing = false;
            _lastSyncSuccess = false;
            _lastSyncTime = DateTime.now();
            _setError(state.message ?? 'Sync failed');
            _persistConfig();
            break;

          case SyncStateType.conflict:
            if (state.conflict != null) {
              _pendingConflicts.add(state.conflict!);
            }
            break;
        }

        notifyListeners();
      },
      onError: (error, stackTrace) {
        AppLogger.instance.error(
          '[$_tag] Sync state listener error',
          error,
          stackTrace,
        );
      },
    );
  }

  /// Load recent sync logs
  Future<void> _loadRecentLogs() async {
    try {
      if (_syncMethod == SyncMethod.webdav) {
        _recentLogs = _webDavSyncManager.getRecentLogs(limit: 20);
        AppLogger.instance.debug(
          '[$_tag] Loaded ${_recentLogs.length} recent logs',
        );
      } else {
        _recentLogs = [];
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to load recent logs',
        e,
        stackTrace,
      );
    }
  }

  /// Load pending conflicts
  Future<void> _loadPendingConflicts() async {
    try {
      if (_syncMethod == SyncMethod.webdav) {
        _pendingConflicts = _webDavSyncManager.getPendingConflicts().toList();
        AppLogger.instance.debug(
          '[$_tag] Loaded ${_pendingConflicts.length} pending conflicts',
        );
      } else {
        _pendingConflicts = [];
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to load pending conflicts',
        e,
        stackTrace,
      );
    }
  }

  /// Perform manual sync
  Future<void> syncNow() => _manualSync(retry: false);

  Future<void> retryFailedSync() => _manualSync(retry: true);

  Future<void> _manualSync({required bool retry}) async {
    if (!_observing && _initialization != null) await _initialization;
    await _runSync(retry: retry);
  }

  bool get _autoEligible =>
      !_disposed &&
      _foreground &&
      _autoSyncEnabled &&
      _syncMethod == SyncMethod.webdav;

  Duration get _interval =>
      Duration(minutes: _autoSyncInterval.clamp(5, 1440).toInt());

  void _scheduleAutoSync() {
    _timer?.cancel();
    _timer = null;
    if (_autoEligible) {
      _timer = Timer.periodic(_interval, (_) => unawaited(runAutoSyncIfDue()));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_foreground == resumed) return;
    _foreground = resumed;
    if (!resumed) {
      _preflightGeneration++;
      if (_manualSyncRun != null) cancelSync();
    }
    _scheduleAutoSync();
    if (resumed) unawaited(runAutoSyncIfDue());
  }

  bool get _autoDue {
    if (!_autoEligible) return false;
    final last = [_lastAutoAttempt, _lastSuccessfulSyncTime]
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (latest, date) =>
              latest == null || date.isAfter(latest) ? date : latest,
        );
    return last == null || _now().difference(last) >= _interval;
  }

  Future<void> runAutoSyncIfDue() async {
    if (!_autoDue || syncBusy) return;
    await _runSync(automatic: true, retry: _failedStages.isNotEmpty);
  }

  Future<void> _runSync({bool automatic = false, bool retry = false}) async {
    if (_disposed || syncBusy) return;

    if (!automatic) _clearError();
    if (_syncMethod == SyncMethod.none) {
      _lastSyncSuccess = false;
      _syncMessage = '未选择同步方式';
      notifyListeners();
      return;
    }
    final generation = _preflightGeneration;
    bool canStart() =>
        !_disposed &&
        !syncBusy &&
        generation == _preflightGeneration &&
        _syncMethod == SyncMethod.webdav &&
        (!automatic || _autoDue);

    // Check automatic network policy before even probing a saved account.
    List<ConnectivityResult>? networks;
    Future<void> checkNetwork() async {
      try {
        networks = await _checkConnectivity();
      } catch (error, stack) {
        AppLogger.instance.warning(
          '自动同步网络检查失败，已跳过本次同步',
          error.runtimeType,
          stack,
        );
        networks = const [ConnectivityResult.none];
      }
    }

    bool networkAllowed() {
      final checked = networks;
      return checked == null ||
          (checked.isNotEmpty &&
              !checked.contains(ConnectivityResult.none) &&
              (!_syncOnlyOnWifi || checked.contains(ConnectivityResult.wifi)));
    }

    if (automatic) {
      await checkNetwork();
      if (!canStart() || !networkAllowed()) return;
    }

    if (!webDavService.isConfigured) {
      final unavailable = await WebDavSyncManager.recoverConnection(
        webDavService,
      );
      if (!canStart()) return;
      if (!webDavService.isConfigured) {
        _lastSyncSuccess = false;
        _syncMessage = null;
        _setError(unavailable ?? 'WebDAV 服务器暂不可用，请重试');
        return;
      }
      if (automatic) {
        await checkNetwork();
        if (!canStart() || !networkAllowed() || !webDavService.isConfigured) {
          return;
        }
      }
    }
    if (!canStart()) return;

    if (!SyncRunGate.tryAcquire()) {
      if (!automatic) _setError('已有同步正在进行，请稍后重试');
      return;
    }
    _syncProgress = 0.0;
    _draining = true;
    final run = Object();
    _manualSyncRun = run;
    _isSyncing = true;
    _syncMessage = '正在准备同步…';
    notifyListeners();

    bool isCancelled() =>
        _manualSyncRun != run || (automatic && !_autoEligible);

    final resolution = _defaultConflictResolution.toConflictAction();
    final stages =
        <(String, Future<SyncResult> Function(void Function(int, int)))>[
          (
            '阅读进度',
            (report) => _readingProgressSyncService.syncAllProgress(
              conflictResolution: resolution,
              onProgress: report,
              isCancelled: isCancelled,
            ),
          ),
          (
            '书签',
            (report) => _bookmarkSyncService.syncAllBookmarks(
              conflictResolution: resolution,
              onProgress: report,
              isCancelled: isCancelled,
            ),
          ),
          (
            '批注',
            (report) => _annotationSyncService.syncAllAnnotations(
              conflictResolution: resolution,
              onProgress: report,
              isCancelled: isCancelled,
            ),
          ),
          (
            '应用配置',
            (_) => _configSyncService.syncConfig(
              conflictResolution: resolution,
              isCancelled: isCancelled,
            ),
          ),
        ];
    final failures = <String>[];
    var empty = true;
    final failed = <String>{};
    final retrying = retry && _failedStages.isNotEmpty;
    final selectedCount = retrying ? _failedStages.length : stages.length;
    try {
      if (automatic) _lastAutoAttempt = _now();
      _clearError();
      var completed = 0;
      if (!retrying) _stageResults.clear();
      for (var index = 0; index < stages.length; index++) {
        if (_manualSyncRun != run) return;
        if (automatic && !_autoEligible) {
          cancelSync();
          return;
        }
        final (name, sync) = stages[index];
        if (retrying && !_failedStages.contains(name)) continue;
        var acceptingProgress = true;
        _syncMessage = '正在同步$name…';
        _syncProgress = completed / selectedCount;
        notifyListeners();
        if (_manualSyncRun != run) return;
        try {
          final result = await sync((current, total) {
            if (!acceptingProgress || _manualSyncRun != run) return;
            if (automatic && !_autoEligible) {
              cancelSync();
              return;
            }
            if (total <= 0) return;
            final fraction = (current / total).clamp(0.0, 1.0);
            _syncProgress = (completed + fraction) / selectedCount;
            _syncMessage = '正在同步$name $current/$total';
            notifyListeners();
          });
          if (_manualSyncRun != run) return;
          if (automatic && !_autoEligible) {
            cancelSync();
            return;
          }
          _stageResults[name] = result;
          if (!result.success) {
            failed.add(name);
            failures.add('$name：${result.error ?? '同步失败'}');
          } else {
            final stats = result.stats;
            empty =
                empty &&
                stats != null &&
                stats.totalSynced == 0 &&
                stats.totalConflicts == 0;
          }
        } catch (e, stackTrace) {
          if (_manualSyncRun != run) return;
          AppLogger.instance.error(
            '[$_tag] Failed to sync $name',
            e,
            stackTrace,
          );
          failures.add('$name：$e');
          failed.add(name);
          _stageResults[name] = SyncResult.failure(e.toString());
        } finally {
          acceptingProgress = false;
        }
        completed++;
        if (_observing && _manualSyncRun == run) {
          final result = _stageResults[name]!;
          final log = _webDavSyncManager.logService;
          final id = await log.logSyncStart(
            remotePath: name,
            direction: SyncDirection.bidirectional,
            strategy: automatic ? SyncStrategy.auto : SyncStrategy.manual,
          );
          await log.logSyncComplete(
            logId: id,
            success: result.success,
            error: result.error,
            filesCount: result.stats?.totalSynced,
            conflictsCount: result.stats?.totalConflicts,
            durationMs: result.stats?.syncDuration.inMilliseconds,
          );
        }
      }
      if (_manualSyncRun != run) return;
      if (automatic && !_autoEligible) {
        cancelSync();
        return;
      }

      _failedStages
        ..clear()
        ..addAll(failed);
      _lastSyncSuccess = failures.isEmpty;
      _syncProgress = 1.0;
      if (_lastSyncSuccess) {
        _lastSyncTime = _now();
        _lastSuccessfulSyncTime = _lastSyncTime;
        if (automatic) _lastAutoSuccess = _lastSyncTime;
        _syncMessage = empty ? '没有需要同步的数据' : '同步完成';
      } else {
        _syncMessage = null;
        final summary = failures.length == selectedCount ? '同步失败' : '部分同步失败';
        _error = '$summary\n${failures.join('\n')}';
      }
    } finally {
      try {
        if (_manualSyncRun == run) {
          _manualSyncRun = null;
          _isSyncing = false;
          if (_syncProgress == 1) await _persistConfig();
          if (_observing && _syncProgress == 1) await _loadRecentLogs();
        }
      } finally {
        _draining = false;
        SyncRunGate.release();
        if (!_disposed) notifyListeners();
      }
    }
  }

  /// Cancel ongoing sync
  void cancelSync() {
    _preflightGeneration++;
    if (!_isSyncing) return;

    if (_manualSyncRun != null) {
      // Discard late results, but keep the exclusive lease until I/O drains.
      _manualSyncRun = null;
      _isSyncing = false;
      _lastSyncSuccess = false;
      _syncMessage = '同步已取消';
      _syncProgress = 0.0;
      notifyListeners();
      return;
    }

    try {
      if (_syncMethod == SyncMethod.webdav) {
        _webDavSyncManager.cancelSync();
      }
      _isSyncing = false;
      _syncMessage = '同步已取消';
      _syncProgress = 0.0;
      notifyListeners();

      AppLogger.instance.info('[$_tag] Sync cancelled by user');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] Failed to cancel sync', e, stackTrace);
    }
  }

  /// 取消所有进行中的操作
  void cancelAllOperations() {
    if (_isSyncing) {
      cancelSync();
    }
  }

  /// Set sync method
  Future<bool> setSyncMethod(SyncMethod method) => _persistConfig(
    key: 'syncMethod',
    value: method.index,
    apply: () {
      _preflightGeneration++;
      if (_manualSyncRun != null) cancelSync();
      _syncMethod = method;
      _clearError();
      _syncMessage = null;
      _setupSyncStateListener();
      _failedStages.clear();
      _stageResults.clear();
      _scheduleAutoSync();
    },
  );

  Future<bool> setAutoSyncEnabled(bool enabled) => _persistConfig(
    key: 'autoSyncEnabled',
    value: enabled,
    apply: () {
      _preflightGeneration++;
      _autoSyncEnabled = enabled;
      _scheduleAutoSync();
    },
  );

  Future<bool> setAutoSyncInterval(int minutes) async {
    if (minutes < 5 || minutes > 1440) return false;
    return _persistConfig(
      key: 'autoSyncInterval',
      value: minutes,
      apply: () {
        _autoSyncInterval = minutes;
        _scheduleAutoSync();
      },
    );
  }

  Future<bool> setSyncOnlyOnWifi(bool enabled) => _persistConfig(
    key: 'syncOnlyOnWifi',
    value: enabled,
    apply: () {
      _preflightGeneration++;
      _syncOnlyOnWifi = enabled;
    },
  );

  Future<bool> setDefaultConflictResolution(ConflictResolution resolution) =>
      _persistConfig(
        key: 'defaultConflictResolution',
        value: resolution.index,
        apply: () => _defaultConflictResolution = resolution,
      );

  /// Resolve a specific conflict
  Future<void> resolveConflict(
    String conflictId,
    ConflictResolution resolution,
  ) async {
    try {
      if (_syncMethod == SyncMethod.webdav) {
        await _webDavSyncManager.resolveConflict(conflictId, resolution);
      }
      _pendingConflicts.removeWhere((c) => c.id == conflictId);
      notifyListeners();

      AppLogger.instance.info('[$_tag] Conflict resolved: $conflictId');
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to resolve conflict',
        e,
        stackTrace,
      );
      _setError('Failed to resolve conflict: $e');
    }
  }

  /// Test WebDAV connection
  Future<bool> testConnection() async {
    try {
      AppLogger.instance.debug('[$_tag] Testing connection for $_syncMethod');

      if (_syncMethod == SyncMethod.webdav) {
        return await _webDavSyncManager.testConnection();
      } else {
        return false;
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to test connection',
        e,
        stackTrace,
      );
      return false;
    }
  }

  /// Clear sync cache
  Future<void> clearCache() async {
    try {
      if (_syncMethod == SyncMethod.webdav) {
        await _webDavSyncManager.clearCache();
      }
      notifyListeners();

      AppLogger.instance.info('[$_tag] Sync cache cleared');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] Failed to clear cache', e, stackTrace);
    }
  }

  /// Clear sync logs
  Future<void> clearLogs({int? daysToKeep}) async {
    try {
      if (_syncMethod == SyncMethod.webdav) {
        await _webDavSyncManager.clearLogs(daysToKeep: daysToKeep);
      }
      await _loadRecentLogs();
      notifyListeners();

      AppLogger.instance.info('[$_tag] Sync logs cleared');
    } catch (e, stackTrace) {
      AppLogger.instance.error('[$_tag] Failed to clear logs', e, stackTrace);
    }
  }

  // Private helper methods
  void _setError(String error) {
    _error = error;
    notifyListeners();
  }

  void _clearError() {
    _error = null;
  }

  void clearError() {
    _clearError();
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    if (_manualSyncRun != null) {
      _manualSyncRun = null;
      _isSyncing = false;
    }
    cancelAllOperations();
    _syncStateSubscription?.cancel();
    _webDavSyncManager.dispose();
    AppLogger.instance.debug('[$_tag] Sync provider disposed');
    super.dispose();
  }
}
