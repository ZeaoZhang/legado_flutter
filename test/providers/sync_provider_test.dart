import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:logging/logging.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/models/sync/sync_method.dart';
import 'package:legado_ios/models/sync/sync_package.dart';
import 'package:legado_ios/models/sync/sync_state.dart';
import 'package:legado_ios/models/webdav_config.dart';
import 'package:legado_ios/pages/settings/sync_settings_page.dart';
import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/services/state_persistence_service.dart';
import 'package:legado_ios/services/sync/annotation_sync_service.dart';
import 'package:legado_ios/services/sync/bookmark_sync_service.dart';
import 'package:legado_ios/services/sync/config_sync_service.dart';
import 'package:legado_ios/services/sync/reading_progress_sync_service.dart';
import 'package:legado_ios/services/sync/webdav_sync_manager.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/utils/device_info.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import '../services/sync/memory_webdav_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Stages stages;
  late _Manager manager;
  late _Persistence persistence;
  late SyncProvider provider;
  late ConnectivityResult network;
  late DateTime now;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    network = ConnectivityResult.wifi;
    now = DateTime(2025);
    stages = _Stages();
    manager = _Manager();
    persistence = _Persistence();
    provider = SyncProvider(
      now: () => now,
      checkConnectivity: () async => [network],
      webDavSyncManager: manager,
      persistenceService: persistence,
      readingProgressSyncService: _Progress(stages),
      bookmarkSyncService: _Bookmarks(stages),
      annotationSyncService: _Annotations(stages),
      configSyncService: _Config(stages),
    );
    addTearDown(provider.dispose);
  });

  test(
    'WebDAV uses reader typography and preserves device-only settings',
    () async {
      SharedPreferences.setMockInitialValues({'text_size': 12});
      await DeviceInfo.initialize();
      final prefs = await SharedPreferences.getInstance();
      final reader = ReadConfigManager(sharedPreferences: prefs);
      await reader.updateField(
        (c) => c.copyWith(textSize: 23, lineSpacing: 1.7),
      );
      final remote = MemoryWebDavService();
      final sync = ConfigSyncService(webDavService: remote);
      await sync.init();
      expect((await sync.uploadConfig()).success, isTrue);
      await reader.updateField(
        (c) => c.copyWith(textSize: 17, lineSpacing: 2.1, screenAlwaysOn: true),
      );
      expect((await sync.downloadConfig()).success, isTrue);
      final restored = ReadConfigManager(
        sharedPreferences: prefs,
      ).loadReadConfig();
      expect(restored.textSize, 23);
      expect(restored.lineSpacing, 1.7);
      expect(restored.screenAlwaysOn, isTrue);
    },
  );

  test(
    'automatic config sync uploads and applies remote WebDAV data',
    () async {
      SharedPreferences.setMockInitialValues({'text_size': 22});
      await DeviceInfo.initialize();
      final dav = MemoryWebDavService();
      final local = SyncProvider(
        webDavService: dav,
        persistenceService: _Persistence(),
        readingProgressSyncService: _Progress(stages),
        bookmarkSyncService: _Bookmarks(stages),
        annotationSyncService: _Annotations(stages),
        checkConnectivity: () async => [ConnectivityResult.wifi],
      );
      addTearDown(local.dispose);
      await local.initialize();
      local.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await local.setSyncMethod(SyncMethod.webdav);
      await local.setAutoSyncEnabled(true);
      await local.runAutoSyncIfDue();
      const path = 'config/app_config.json';
      expect(dav.readText(path), contains('22'));
      expect(local.lastAutoSync, isNotNull);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('text_size', 31);
      await local.setDefaultConflictResolution(ConflictResolution.useRemote);
      await local.syncNow();
      expect(prefs.getInt('text_size'), 22);
      expect(dav.uploadPaths, [path]);
    },
  );

  test(
    'connectivity errors block auto sync and log context without secrets',
    () async {
      final previousLevel = Logger.root.level;
      Logger.root.level = Level.WARNING;
      addTearDown(() => Logger.root.level = previousLevel);
      final records = <LogRecord>[];
      final listener = Logger.root.onRecord.listen(records.add);
      addTearDown(listener.cancel);
      final local = SyncProvider(
        persistenceService: _Persistence(),
        webDavService: MemoryWebDavService(),
        readingProgressSyncService: _Progress(stages),
        checkConnectivity: () async => throw StateError('private-network-name'),
      );
      addTearDown(local.dispose);
      await local.setSyncMethod(SyncMethod.webdav);
      await local.setAutoSyncEnabled(true);
      await local.runAutoSyncIfDue();
      expect(stages.calls, 0);
      final warning = records.firstWhere(
        (r) => r.message.contains('自动同步网络检查失败'),
      );
      expect(warning.stackTrace, isNotNull);
      expect(
        '${warning.message} ${warning.error}',
        isNot(contains('private-network-name')),
      );
    },
  );

  test(
    'progress created by another client during first PUT is not overwritten',
    () async {
      final dav = _RacedProgress();
      final books = _TwoBooks();
      final service = ReadingProgressSyncService(
        webDavService: dav,
        bookRepository: books,
      );
      final result = await service.syncProgress(
        (await books.getAllBooks()).first,
        conflictResolution: ConflictAction.skip,
      );
      expect(result.success, isFalse);
      expect(result.error, contains('冲突'));
      expect(dav.uploadPaths, isEmpty);
    },
  );

  test(
    'automatic sync waits for foreground Wi-Fi and retries only failed stages',
    () async {
      await provider.setSyncMethod(SyncMethod.webdav);
      await provider.setAutoSyncEnabled(true);
      network = ConnectivityResult.mobile;
      await provider.runAutoSyncIfDue();
      expect(stages.calls, 0);
      expect(provider.lastAutoSync, isNull);

      provider.didChangeAppLifecycleState(AppLifecycleState.paused);
      network = ConnectivityResult.wifi;
      await provider.runAutoSyncIfDue();
      expect(stages.calls, 0);

      final failed = Completer<void>();
      stages.config = () async => SyncResult.failure('offline');
      provider.addListener(() {
        if (!failed.isCompleted && !provider.syncBusy && provider.hasError) {
          failed.complete();
        }
      });
      provider.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await failed.future;
      expect(stages.calls, 4);
      expect(provider.lastAutoSync, isNull);
      stages.config = () async => _changed;
      await provider.retryFailedSync();
      expect(stages.calls, 5);
      expect(provider.lastSyncSuccess, isTrue);
    },
  );

  testWidgets('WebDAV 同步设置写入失败保留原规则，不误启自动同步', (tester) async {
    await provider.setSyncMethod(SyncMethod.webdav);
    persistence.reject = true;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: SyncSettingsPage()),
      ),
    );
    await tester.tap(find.text('前台自动同步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('同步设置保存失败'), findsOneWidget);
    expect(provider.autoSyncEnabled, false);
    await provider.setAutoSyncInterval(15);
    await provider.setDefaultConflictResolution(ConflictResolution.useRemote);
    await provider.setSyncOnlyOnWifi(false);
    expect(provider.autoSyncInterval, 30);
    expect(provider.defaultConflictResolution, ConflictResolution.useLocal);
    expect(provider.syncOnlyOnWifi, true);
    await tester.pump(const Duration(minutes: 30));
    expect(stages.calls, 0);
    await provider.setSyncMethod(SyncMethod.none);
    expect(provider.syncMethod, SyncMethod.webdav);
    persistence.reject = false;
    await provider.setSyncMethod(SyncMethod.none);
    expect(provider.syncMethod, SyncMethod.none);
  });

  test('快速更改同步规则时按顺序提交，避免旧写入覆盖新选择', () async {
    final gate = persistence.holdFirst = Completer<void>();
    final first = provider.setAutoSyncInterval(15);
    final last = provider.setAutoSyncInterval(30);
    await Future<void>.delayed(Duration.zero);
    expect(provider.autoSyncInterval, 30);
    gate.complete();
    await first;
    await last;
    expect(persistence.config?['autoSyncInterval'], 30);
    expect(provider.autoSyncInterval, 30);
  });

  testWidgets('慢速 WebDAV 初始化不会覆盖正在编辑的地址', (tester) async {
    SharedPreferences.setMockInitialValues({
      'webdav_url': 'https://old.invalid',
      'webdav_username': 'reader',
      'webdav_password': 'test',
    });
    final connected = Completer<void>();
    final remote = WebDavService.testing(ping: (_) => connected.future);
    final sync = SyncProvider(
      webDavService: remote,
      persistenceService: persistence,
    );
    addTearDown(sync.dispose);
    await sync.setSyncMethod(SyncMethod.webdav);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sync,
        child: const MaterialApp(home: SyncSettingsPage()),
      ),
    );
    await tester.tap(find.text('WebDAV 服务器'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).first,
      'https://new.invalid',
    );
    connected.complete();
    await tester.pumpAndSettle();
    expect(remote.isConfigured, true);
    expect(find.text('https://new.invalid'), findsOneWidget);
    expect(find.text('reader'), findsNothing);
  });

  testWidgets('在服务器页保存和清除账号后，同步设置立即更新地址', (tester) async {
    final remote = WebDavService.testing(ping: (_) async {});
    final sync = SyncProvider(
      webDavService: remote,
      persistenceService: persistence,
    );
    addTearDown(sync.dispose);
    await sync.setSyncMethod(SyncMethod.webdav);
    await sync.syncNow();
    expect(sync.hasError, true);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: sync,
        child: const MaterialApp(home: SyncSettingsPage()),
      ),
    );
    await tester.tap(find.text('WebDAV 服务器'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'https://test.invalid');
    await tester.enterText(fields.at(1), 'reader');
    await tester.enterText(fields.at(2), 'sample');
    await tester.tap(find.byTooltip('保存'));
    await tester.pumpAndSettle();
    expect(remote.isConfigured, true);
    expect(sync.hasError, false);
    expect(find.textContaining('test.invalid'), findsOneWidget);
    await tester.tap(find.text('WebDAV 服务器'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除本机登录信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('test.invalid'), findsNothing);
    expect(find.text('未配置'), findsOneWidget);
  });

  testWidgets('foreground timer runs only at the configured interval', (
    tester,
  ) async {
    await provider.setSyncMethod(SyncMethod.webdav);
    await provider.setAutoSyncInterval(5);
    await provider.setAutoSyncEnabled(true);
    const interval = Duration(minutes: 5);
    await tester.pump(const Duration(minutes: 4));
    expect(stages.calls, 0);
    now = now.add(interval);
    await tester.pump(const Duration(minutes: 1));
    expect(stages.calls, 4);
    await provider.setAutoSyncEnabled(false);
    now = now.add(interval);
    await tester.pump(interval);
    expect(stages.calls, 4);
  });

  testWidgets(
    'settings shows the last success alongside failure and allows retry',
    (tester) async {
      await provider.setSyncMethod(SyncMethod.webdav);
      await provider.syncNow();
      stages.config = () async => SyncResult.failure('config unavailable');
      await provider.syncNow();
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider.value(
            value: provider,
            child: const SyncSettingsPage(),
          ),
        ),
      );

      expect(find.text('上次成功同步'), findsOneWidget);
      expect(find.textContaining('部分同步失败'), findsOneWidget);
      final retry = find.text('重试同步');
      expect(retry, findsOneWidget);
      stages.config = () async => _changed;
      await Scrollable.ensureVisible(tester.element(retry), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('立即同步'), findsOneWidget);
      expect(find.text('上次成功同步'), findsOneWidget);
      expect(find.textContaining('config unavailable'), findsNothing);
    },
  );

  test(
    'four successful results finish a manual sync without manager events',
    () async {
      await provider.setSyncMethod(SyncMethod.webdav);
      final progress = <double>[];
      provider.addListener(() => progress.add(provider.syncProgress));
      stages.progress = (report) async {
        report?.call(0, 0);
        return _changed;
      };

      await provider.syncNow();

      expect(provider.isSyncing, isFalse);
      expect(stages.calls, 4);
      expect(provider.lastSyncSuccess, isTrue);
      expect(provider.syncProgress, 1);
      expect(progress, everyElement(inInclusiveRange(0, 1)));
      expect(provider.lastSuccessfulSyncTime, isNotNull);
      expect(persistence.config?['lastSyncTime'], isNotNull);
    },
  );

  test(
    'returned and thrown stage failures are reported together; retry clears them',
    () async {
      await provider.setSyncMethod(SyncMethod.webdav);
      await provider.syncNow();
      final successTime = provider.lastSuccessfulSyncTime;
      final persistedTime = persistence.config?['lastSyncTime'];
      stages.bookmarks = () async => SyncResult.failure('bookmark unavailable');
      stages.annotations = () async =>
          throw StateError('annotation unavailable');
      stages.config = () async => SyncResult.failure('config unavailable');

      await provider.syncNow();

      expect(provider.isSyncing, isFalse);
      expect(provider.lastSyncSuccess, isFalse);
      expect(
        provider.error,
        allOf(
          contains('bookmark unavailable'),
          contains('annotation unavailable'),
          contains('config unavailable'),
        ),
      );
      expect(provider.lastSuccessfulSyncTime, successTime);
      expect(persistence.config?['lastSyncTime'], persistedTime);

      stages.bookmarks = stages.annotations = stages.config = () async =>
          _changed;
      final retry = provider.syncNow();
      expect(provider.hasError, isFalse);
      await retry;
      expect(provider.lastSyncSuccess, isTrue);
      expect(provider.isSyncing, isFalse);
    },
  );

  test(
    'disabled and unconfigured attempts stop without doing sync work',
    () async {
      await provider.syncNow();
      expect(provider.isSyncing, isFalse);
      expect(provider.syncMessage, contains('未选择'));
      await provider.setSyncMethod(SyncMethod.webdav);
      manager.service.configured = false;
      await provider.syncNow();
      expect(provider.isSyncing, isFalse);
      expect(provider.error, contains('未配置'));
      expect(provider.lastSuccessfulSyncTime, isNull);
      expect(stages.calls, 0);
      await provider.setSyncMethod(SyncMethod.none);
      expect(provider.error, isNull);
    },
  );

  test(
    'manual data sync recovers a saved account after offline launch',
    () async {
      await provider.setSyncMethod(SyncMethod.webdav);
      manager.service
        ..configured = false
        ..hasSavedAccount = true;
      await provider.syncNow();
      expect(provider.error, contains('暂不可用'));
      expect(stages.calls, 0);

      manager.service.onInit = () async => manager.service.configured = true;
      await provider.syncNow();
      expect(provider.lastSyncSuccess, isTrue);
      expect(stages.calls, 4);
    },
  );

  test(
    'automatic recovery cannot start stages after entering background',
    () async {
      await provider.setSyncMethod(SyncMethod.webdav);
      await provider.setAutoSyncEnabled(true);
      final started = Completer<void>();
      final reconnect = Completer<void>();
      manager.service
        ..configured = false
        ..hasSavedAccount = true
        ..onInit = () async {
          started.complete();
          await reconnect.future;
          manager.service.configured = true;
        };
      final run = provider.runAutoSyncIfDue();
      await started.future;
      provider.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(
        SyncRunGate.tryAcquire(),
        isTrue,
        reason: 'a reconnect must not hold the sync lease',
      );
      SyncRunGate.release();
      reconnect.complete();
      await run;
      expect(stages.calls, 0);
      expect(provider.lastAutoSync, isNull);
    },
  );

  test(
    'legacy preferences fill gaps without replacing explicit choices',
    () async {
      SharedPreferences.setMockInitialValues({
        'auto_sync_enabled': true,
        'auto_sync_interval_minutes': 45,
        'default_conflict_resolution': 'useRemote',
        'sync_only_on_wifi': false,
      });
      persistence.config = {'autoSyncEnabled': false};
      await provider.initialize();
      expect(provider.autoSyncEnabled, isFalse);
      expect(provider.autoSyncInterval, 45);
      expect(provider.syncOnlyOnWifi, isFalse);
      expect(provider.defaultConflictResolution, ConflictResolution.useRemote);
      expect(persistence.config?['autoSyncInterval'], 45);
    },
  );

  test(
    'backgrounding during a book probe stops transfers and the next book',
    () async {
      await DeviceInfo.initialize();
      final dav = _PausedProbeWebDav();
      final local = SyncProvider(
        webDavService: dav,
        persistenceService: _Persistence(),
        bookRepository: _TwoBooks(),
        bookmarkSyncService: _Bookmarks(stages),
        annotationSyncService: _Annotations(stages),
        configSyncService: _Config(stages),
      );
      addTearDown(local.dispose);
      await local.setSyncMethod(SyncMethod.webdav);
      final run = local.syncNow();
      await dav.started.future;
      local.didChangeAppLifecycleState(AppLifecycleState.paused);
      dav.probe.complete(false);
      await run;

      expect(dav.probes, 1);
      expect(dav.uploadPaths, isEmpty);
      expect(stages.calls, 0);
      expect(local.syncMessage, '同步已取消');
    },
  );

  test('all stages can complete successfully with no data', () async {
    await provider.setSyncMethod(SyncMethod.webdav);
    stages.progress = (_) async => _empty;
    stages.bookmarks = stages.annotations = stages.config = () async => _empty;
    await provider.syncNow();
    expect(provider.isSyncing, isFalse);
    expect(provider.hasError, isFalse);
    expect(provider.syncMessage, contains('没有需要同步的数据'));
  });

  test('manager idle events do not end a pending manual sync', () async {
    await provider.setSyncMethod(SyncMethod.webdav);
    final pending = Completer<SyncResult>();
    stages.progress = (_) => pending.future;
    final run = provider.syncNow();
    manager.states.add(SyncState.idle());
    expect(provider.isSyncing, isTrue);
    pending.complete(_changed);
    await run;
    expect(provider.isSyncing, isFalse);
    expect(provider.lastSyncSuccess, isTrue);
  });

  test(
    'cancelled work cannot change the result of a retry or start another stage',
    () async {
      await provider.setSyncMethod(SyncMethod.webdav);
      final pending = Completer<SyncResult>();
      void Function(int, int)? lateProgress;
      stages.progress = (report) {
        lateProgress = report;
        return pending.future;
      };
      final cancelled = provider.syncNow();
      await provider.syncNow();
      expect(stages.calls, 1);
      provider.cancelSync();
      expect(provider.isSyncing, isFalse);
      expect(provider.syncMessage, '同步已取消');
      expect(provider.lastSuccessfulSyncTime, isNull);
      expect(stages.calls, 1);

      stages.progress = (_) async => _changed;
      await provider.syncNow();
      expect(stages.calls, 1, reason: 'cancelled requests must drain first');
      lateProgress?.call(1, 2);
      pending.completeError(StateError('late failure'));
      await cancelled;
      await provider.syncNow();
      expect(provider.syncMessage, '同步完成');
      expect(provider.syncProgress, 1);
      expect(provider.hasError, isFalse);
      expect(provider.lastSuccessfulSyncTime, isNotNull);
      expect(stages.calls, 5);
    },
  );
}

const _changed = SyncResult(success: true);
const _empty = SyncResult(
  success: true,
  stats: SyncStats(
    progressSynced: 0,
    progressConflicts: 0,
    bookmarksSynced: 0,
    bookmarksConflicts: 0,
    configSynced: 0,
    syncDuration: Duration.zero,
  ),
);

class _Stages {
  int calls = 0;
  Future<SyncResult> Function(void Function(int, int)?) progress = (_) async =>
      _changed;
  Future<SyncResult> Function() bookmarks = () async => _changed;
  Future<SyncResult> Function() annotations = () async => _changed;
  Future<SyncResult> Function() config = () async => _changed;

  Future<SyncResult> run(Future<SyncResult> Function() stage) {
    calls++;
    return stage();
  }
}

class _Progress extends Fake implements ReadingProgressSyncService {
  _Progress(this.stages);
  final _Stages stages;
  @override
  Future<SyncResult> syncAllProgress({
    ConflictAction conflictResolution = ConflictAction.merge,
    void Function(int, int)? onProgress,
    bool Function()? isCancelled,
  }) => stages.run(() => stages.progress(onProgress));
}

class _Bookmarks extends Fake implements BookmarkSyncService {
  _Bookmarks(this.stages);
  final _Stages stages;
  @override
  Future<SyncResult> syncAllBookmarks({
    ConflictAction conflictResolution = ConflictAction.merge,
    void Function(int, int)? onProgress,
    bool Function()? isCancelled,
  }) => stages.run(stages.bookmarks);
}

class _Annotations extends Fake implements AnnotationSyncService {
  _Annotations(this.stages);
  final _Stages stages;
  @override
  Future<SyncResult> syncAllAnnotations({
    ConflictAction conflictResolution = ConflictAction.merge,
    void Function(int, int)? onProgress,
    bool Function()? isCancelled,
  }) => stages.run(stages.annotations);
}

class _Config extends Fake implements ConfigSyncService {
  _Config(this.stages);
  final _Stages stages;
  @override
  Future<void> init() async {}
  @override
  Future<SyncResult> syncConfig({
    ConflictAction conflictResolution = ConflictAction.useRemote,
    bool Function()? isCancelled,
  }) => stages.run(stages.config);
}

class _Manager extends Fake implements WebDavSyncManager {
  final service = _WebDav();
  final states = StreamController<SyncState>.broadcast(sync: true);
  @override
  Future<void> init() async {}
  @override
  set autoSyncRunner(Future<void> Function()? value) {}
  @override
  WebDavService get webDavService => service;
  @override
  Stream<SyncState> get syncStateStream => states.stream;
  @override
  void dispose() => unawaited(states.close());
}

class _WebDav extends Fake implements WebDavService {
  bool configured = true;
  @override
  bool hasSavedAccount = false;
  Future<void> Function()? onInit;
  @override
  Future<void> init() async => await onInit?.call();
  @override
  WebDavConfig? get config => null;
  @override
  bool get isConfigured => configured;
}

class _PausedProbeWebDav extends MemoryWebDavService {
  final started = Completer<void>();
  final probe = Completer<bool>();
  int probes = 0;

  @override
  Future<bool> exists(String remotePath) async {
    if (++probes == 1) started.complete();
    return probe.future;
  }
}

class _RacedProgress extends MemoryWebDavService {
  @override
  Future<bool> exists(String remotePath) async {
    writeText(
      remotePath,
      '{"name":"One","author":"Author","dur_chapter_index":5,"dur_chapter_pos":10,"dur_chapter_time":123,"last_sync_time":123}',
    );
    return false;
  }
}

class _TwoBooks extends Fake implements BookRepository {
  @override
  Future<List<Book>> getAllBooks({String? orderBy, int? limit}) async => [
    Book(bookUrl: 'one', name: 'One', author: 'Author'),
    Book(bookUrl: 'two', name: 'Two', author: 'Author'),
  ];
}

class _Persistence extends Fake implements StatePersistenceService {
  Map<String, dynamic>? config;
  bool reject = false;
  Completer<void>? holdFirst;
  @override
  Future<T?> loadState<T>(String key) async => config as T?;
  @override
  Future<bool> saveState(String key, dynamic state) async {
    if (reject) return false;
    final pending = holdFirst;
    holdFirst = null;
    if (pending != null) await pending.future;
    config = state as Map<String, dynamic>;
    return true;
  }
}
