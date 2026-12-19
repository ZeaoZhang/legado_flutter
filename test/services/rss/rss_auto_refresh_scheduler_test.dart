import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/rss/rss_auto_refresh_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:workmanager/workmanager.dart';

const _enabled = 'rss_auto_refresh_enabled';
const _interval = 'rss_auto_refresh_interval';
const _scheduled = 'rss_auto_refresh_scheduled';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Construct the singleton before replacing its platform implementation.
  Workmanager();

  test(
    'iOS submission failure preserves the saved settings and is surfaced',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      SharedPreferences.setMockInitialValues({
        _enabled: true,
        _interval: 60,
        _scheduled: true,
      });
      const channel = MethodChannel('legado/rss_background');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final attempts = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'apply');
        attempts.add(call.arguments);
        throw PlatformException(code: 'rss_schedule_failed');
      });
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(channel, null);
      });

      await expectLater(
        RssAutoRefreshScheduler.setInterval(const Duration(minutes: 30)),
        throwsA(
          isA<PlatformException>().having(
            (error) => error.code,
            'code',
            'rss_schedule_failed',
          ),
        ),
      );
      expect(attempts, [
        {'enabled': true, 'minutes': 30},
      ]);
      final prefs = await SharedPreferences.getInstance();
      expect(
        RssAutoRefreshScheduler.intervalPreference(prefs),
        const Duration(hours: 1),
      );
      expect(RssAutoRefreshScheduler.enabledPreference(prefs), isTrue);
      expect(await RssAutoRefreshScheduler.isScheduled(), isTrue);
    },
  );

  for (final throwsOnWrite in [false, true]) {
    for (final change in ['enable', 'disable', 'interval', 'marker']) {
      test(
        '$change restores the previous schedule on write failure ($throwsOnWrite)',
        () async {
          final wasEnabled = change != 'enable' && change != 'marker';
          final oldInterval = wasEnabled ? const Duration(hours: 1) : null;
          final work = _WorkManager()..interval = oldInterval;
          final previousWork = WorkmanagerPlatform.instance;
          final previousStore = SharedPreferencesStorePlatform.instance;
          SharedPreferences.setMockInitialValues({});
          SharedPreferencesStorePlatform.instance = _RejectingPreferences(
            {
              if (wasEnabled) 'flutter.$_enabled': true,
              if (wasEnabled) 'flutter.$_interval': 60,
              'flutter.$_scheduled': wasEnabled,
            },
            'flutter.${switch (change) {
              'interval' => _interval,
              'marker' => _scheduled,
              _ => _enabled,
            }}',
            throwsOnWrite,
          );
          WorkmanagerPlatform.instance = work;
          RssAutoRefreshScheduler.debugSupportOverride = true;
          addTearDown(() {
            RssAutoRefreshScheduler.debugSupportOverride = null;
            WorkmanagerPlatform.instance = previousWork;
            SharedPreferences.setMockInitialValues({});
            SharedPreferencesStorePlatform.instance = previousStore;
          });

          final prefs = await SharedPreferences.getInstance();
          await expectLater(switch (change) {
            'interval' => RssAutoRefreshScheduler.setInterval(
              const Duration(minutes: 30),
            ),
            _ => RssAutoRefreshScheduler.setEnabled(!wasEnabled),
          }, throwsStateError);
          expect(work.interval, oldInterval);
          expect(prefs.getBool(_enabled), wasEnabled ? true : null);
          expect(work.changes, [
            switch (change) {
              'disable' => null,
              'interval' => const Duration(minutes: 30),
              _ => const Duration(hours: 2),
            },
            oldInterval,
          ]);
          expect(prefs.getInt(_interval), wasEnabled ? 60 : null);
          expect(await RssAutoRefreshScheduler.isScheduled(), wasEnabled);
          await prefs.reload();
          expect(prefs.getBool(_enabled), wasEnabled ? true : null);
          expect(prefs.getInt(_interval), wasEnabled ? 60 : null);
          expect(await RssAutoRefreshScheduler.isScheduled(), wasEnabled);
        },
      );
    }
  }
}

class _RejectingPreferences extends InMemorySharedPreferencesStore {
  _RejectingPreferences(super.data, this.rejectKey, this.throwsOnWrite)
    : super.withData();

  final String rejectKey;
  final bool throwsOnWrite;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key != rejectKey) return super.setValue(valueType, key, value);
    if (throwsOnWrite) throw StateError('write failed');
    return false;
  }
}

class _WorkManager extends WorkmanagerPlatform {
  final changes = <Duration?>[];
  Duration? interval;

  @override
  Future<void> registerPeriodicTask(
    String uniqueName,
    String taskName, {
    Duration? frequency,
    Duration? flexInterval,
    Map<String, dynamic>? inputData,
    Duration? initialDelay,
    Constraints? constraints,
    ExistingPeriodicWorkPolicy? existingWorkPolicy,
    BackoffPolicy? backoffPolicy,
    Duration? backoffPolicyDelay,
    String? tag,
    ForegroundServiceConfig? foregroundServiceConfig,
  }) async {
    interval = frequency;
    changes.add(frequency);
  }

  @override
  Future<void> cancelByUniqueName(String uniqueName) async {
    interval = null;
    changes.add(null);
  }
}
