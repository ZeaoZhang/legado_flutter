import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/sync/sync_method.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/pages/settings/sync_settings_page.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/providers/webdav_sync_provider.dart';
import 'package:legado_ios/services/sync/sync_log_service.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('snapshot transfers require direction-specific confirmation', (
    tester,
  ) async {
    final events = <String>[];
    final snapshot = _Snapshot(events);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SyncProvider>(create: (_) => _Sync()),
          ChangeNotifierProvider<WebDavSyncProvider>(create: (_) => snapshot),
          ChangeNotifierProvider<BookGroupProvider>(
            create: (_) => _Groups(events),
          ),
          ChangeNotifierProvider<BookshelfProvider>(
            create: (_) => _Books(events),
          ),
        ],
        child: const MaterialApp(home: SyncSettingsPage()),
      ),
    );

    await tester.tap(find.text('数据库快照'));
    await tester.pumpAndSettle();
    expect(events, isEmpty);
    expect(find.text('双向同步'), findsNothing);

    await tester.tap(find.text('上传快照'));
    await tester.pumpAndSettle();
    expect(find.textContaining('覆盖服务器上的数据库快照'), findsOneWidget);
    expect(events, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(events, isEmpty);

    await tester.tap(find.text('上传快照'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认上传并覆盖'));
    await tester.pumpAndSettle();
    expect(events, ['upload']);

    await tester.tap(find.text('下载并恢复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('替换本机数据库'), findsOneWidget);
    expect(events, ['upload']);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(events, ['upload']);

    await tester.tap(find.text('下载并恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认下载并替换'));
    await tester.pumpAndSettle();
    expect(events, ['upload', 'download', 'groups', 'books']);

    snapshot.downloadFails = true;
    await tester.tap(find.text('下载并恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认下载并替换'));
    await tester.pumpAndSettle();
    expect(events, ['upload', 'download', 'groups', 'books', 'download']);
  });
}

class _Sync extends ChangeNotifier implements SyncProvider {
  @override
  final webDavService = WebDavService();
  @override
  SyncMethod get syncMethod => SyncMethod.webdav;
  @override
  DateTime? get lastSuccessfulSyncTime => null;
  @override
  bool get autoSyncEnabled => false;
  @override
  bool get syncOnlyOnWifi => false;
  @override
  int get autoSyncInterval => 30;
  @override
  ConflictResolution get defaultConflictResolution =>
      ConflictResolution.useRemote;
  @override
  bool get syncBusy => false;
  @override
  bool get isSyncing => false;
  @override
  bool get hasError => false;
  @override
  String? get error => null;
  @override
  String? get syncMessage => null;
  @override
  Map<Never, Never> get stageResults => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Snapshot extends ChangeNotifier implements WebDavSyncProvider {
  _Snapshot(this.events);
  final List<String> events;
  bool downloadFails = false;

  @override
  bool get isSyncing => false;
  @override
  bool get hasPendingConflicts => false;
  @override
  bool get lastSyncSuccess => true;
  @override
  DateTime? get lastSyncTime => null;
  @override
  String? get syncMessage => null;
  @override
  List<Never> get recentLogs => const [];
  @override
  SyncStatistics get statistics => SyncStatistics(
    totalSyncs: 0,
    successfulSyncs: 0,
    failedSyncs: 0,
    totalConflicts: 0,
    totalSize: 0,
    totalDuration: 0,
    averageDuration: 0,
    successRate: 0,
  );
  @override
  Future<void> loadStatistics() async {}
  @override
  Future<void> uploadAllData() async => events.add('upload');
  @override
  Future<void> downloadAllData() async {
    events.add('download');
    if (downloadFails) throw StateError('download failed');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Groups extends ChangeNotifier implements BookGroupProvider {
  _Groups(this.events);
  final List<String> events;
  @override
  Future<void> loadGroups() async => events.add('groups');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Books extends ChangeNotifier implements BookshelfProvider {
  _Books(this.events);
  final List<String> events;
  @override
  Future<void> loadBooks() async => events.add('books');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
