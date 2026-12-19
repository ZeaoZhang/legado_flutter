import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:legado_ios/pages/rss/rss_auto_refresh_settings_page.dart';
import 'package:legado_ios/services/notification_service.dart';
import 'package:legado_ios/services/rss/rss_notification_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const notificationKey = 'rss_notification_enabled';
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
  const ios = TargetPlatformVariant({TargetPlatform.iOS});

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(notifications, null);
    messenger.setMockMethodCallHandler(permissions, null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    IOSFlutterLocalNotificationsPlugin.registerWith();
  });

  testWidgets('RSS 自动刷新设置会保存开关、间隔和通知配置', (tester) async {
    const schedule = MethodChannel('legado/rss_background');
    messenger.setMockMethodCallHandler(schedule, (call) async {
      expect(call.method, 'apply');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(schedule, null));
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'checkPermissions') return {'isEnabled': true};
      fail('Unexpected notification call: ${call.method}');
    });

    await tester.pumpWidget(
      const MaterialApp(home: RssAutoRefreshSettingsPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('自动刷新设置'), findsOneWidget);
    expect(find.text('2 小时'), findsOneWidget);
    await tester.tap(find.text('自动刷新'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('rss_auto_refresh_enabled'), isTrue);
    expect(prefs.getBool(notificationKey), isNull);

    await tester.tap(find.text('刷新间隔'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 分钟'));
    await tester.pumpAndSettle();
    expect(prefs.getInt('rss_auto_refresh_interval'), 30);

    await tester.tap(find.text('刷新间隔'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(prefs.getInt('rss_auto_refresh_interval'), 30);

    final reminder = find.widgetWithText(SwitchListTile, '新文章通知');
    expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(prefs.getBool(notificationKey), isFalse);

    await tester.tap(find.text('自动刷新'));
    await tester.pumpAndSettle();
    expect(prefs.getBool('rss_auto_refresh_enabled'), isFalse);
    expect(prefs.getBool(notificationKey), isFalse);
  }, variant: ios);

  testWidgets('iOS 提交调度失败时显示错误，不启用自动刷新', (tester) async {
    messenger.setMockMethodCallHandler(notifications, (call) async {
      expect(call.method, 'checkPermissions');
      return {'isEnabled': false};
    });
    const schedule = MethodChannel('legado/rss_background');
    messenger.setMockMethodCallHandler(schedule, (call) async {
      expect(call.method, 'apply');
      throw PlatformException(code: 'rss_schedule_failed');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(schedule, null));
    await tester.pumpWidget(
      const MaterialApp(home: RssAutoRefreshSettingsPage()),
    );
    await tester.pumpAndSettle();
    final refresh = find.widgetWithText(SwitchListTile, '自动刷新');
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.text('无法调度自动刷新，请检查系统设置后重试'), findsOneWidget);
    expect(find.text('已启用自动刷新'), findsNothing);
    expect(tester.widget<SwitchListTile>(refresh).value, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('rss_auto_refresh_enabled'), isNull);
  }, variant: ios);

  testWidgets('已关闭通知的老用户不会被自动开启或申请权限', (tester) async {
    SharedPreferences.setMockInitialValues({
      'rss_auto_refresh_enabled': true,
      notificationKey: false,
    });
    var permissionChecks = 0;
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'checkPermissions') {
        permissionChecks++;
        return {'isEnabled': true};
      }
      fail('Unexpected notification call: ${call.method}');
    });
    await tester.pumpWidget(
      const MaterialApp(home: RssAutoRefreshSettingsPage()),
    );
    await tester.pumpAndSettle();
    final reminder = find.widgetWithText(SwitchListTile, '新文章通知');
    expect(tester.widget<SwitchListTile>(reminder).value, isFalse);
    expect(permissionChecks, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(notificationKey), isFalse);

    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
    expect(permissionChecks, 1);
    expect(prefs.getBool(notificationKey), isTrue);
  }, variant: ios);

  testWidgets('拒绝授权不会清除通知偏好，仍可关闭通知', (tester) async {
    SharedPreferences.setMockInitialValues({
      'rss_auto_refresh_enabled': true,
      notificationKey: false,
    });
    var requests = 0;
    var settingsOpened = 0;
    final response = Completer<bool>();
    messenger.setMockMethodCallHandler(permissions, (call) async {
      expect(call.method, 'openAppSettings');
      settingsOpened++;
      return true;
    });
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'checkPermissions') return {'isEnabled': false};
      if (call.method == 'requestPermissions') {
        requests++;
        return response.future;
      }
      fail('Unexpected notification call: ${call.method}');
    });
    await tester.pumpWidget(
      const MaterialApp(home: RssAutoRefreshSettingsPage()),
    );
    await tester.pumpAndSettle();
    final reminder = find.widgetWithText(SwitchListTile, '新文章通知');
    final prefs = await SharedPreferences.getInstance();
    expect(tester.widget<SwitchListTile>(reminder).value, isFalse);
    expect(requests, 0);
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(prefs.getBool(notificationKey), isTrue);
    expect(requests, 0);
    final request = find.text('申请通知权限');
    await tester.tap(request);
    await tester.tap(request);
    await tester.pump();
    expect(requests, 1);
    expect(tester.widget<SwitchListTile>(reminder).onChanged, isNull);

    response.complete(false);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
    expect(prefs.getBool(notificationKey), isTrue);
    expect(prefs.getBool('rss_auto_refresh_enabled'), isTrue);
    expect(settingsOpened, 0);
    await tester.tap(find.text('打开系统设置'));
    await tester.pumpAndSettle();
    expect(settingsOpened, 1);

    expect(find.text('系统通知权限未开启'), findsOneWidget);
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(tester.widget<SwitchListTile>(reminder).value, isFalse);
    expect(prefs.getBool(notificationKey), isFalse);
  }, variant: ios);

  testWidgets('从系统设置返回时刷新权限提示，不改变通知偏好', (tester) async {
    SharedPreferences.setMockInitialValues({notificationKey: true});
    var granted = false;
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'checkPermissions') return {'isEnabled': granted};
      fail('Unexpected notification call: ${call.method}');
    });
    await tester.pumpWidget(
      const MaterialApp(home: RssAutoRefreshSettingsPage()),
    );
    await tester.pumpAndSettle();
    expect(find.text('系统通知权限未开启'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('系统通知权限未开启'), findsNothing);
    final reminder = find.widgetWithText(SwitchListTile, '新文章通知');
    expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(notificationKey), isTrue);
  }, variant: ios);

  for (final initialOptIn in <bool?>[null, true]) {
    testWidgets('系统拒绝时可退出通知，恢复授权后仍保持关闭 ($initialOptIn)', (tester) async {
      SharedPreferences.setMockInitialValues({
        'rss_auto_refresh_enabled': true,
        notificationKey: ?initialOptIn,
      });
      var granted = false;
      var deliveries = 0;
      messenger.setMockMethodCallHandler(notifications, (call) async {
        if (call.method == 'checkPermissions') return {'isEnabled': granted};
        if (call.method == 'initialize') return true;
        if (call.method == 'show') {
          deliveries++;
          return null;
        }
        fail('Unexpected notification call: ${call.method}');
      });
      const page = MaterialApp(home: RssAutoRefreshSettingsPage());
      await tester.pumpWidget(page);
      await tester.pumpAndSettle();
      final reminder = find.widgetWithText(SwitchListTile, '新文章通知');
      expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
      expect(find.text('系统通知权限未开启'), findsOneWidget);
      expect(find.text('申请通知权限'), findsOneWidget);
      expect(find.text('打开系统设置'), findsOneWidget);
      await tester.tap(reminder);
      await tester.pumpAndSettle();
      expect(find.text('申请通知权限'), findsNothing);
      expect(find.text('打开系统设置'), findsNothing);

      granted = true;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(reminder).value, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(notificationKey), isFalse);
      await RssNotificationManager.showNewArticlesNotification(1);
      expect(deliveries, 0);
    }, variant: ios);
  }

  test('RSS 发送在每次调用时检查权限，不会申请权限', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var granted = false;
    var deliveries = 0;
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'checkPermissions') return {'isEnabled': granted};
      if (call.method == 'initialize') return true;
      if (call.method == 'show') {
        deliveries++;
        return null;
      }
      fail('Unexpected notification call: ${call.method}');
    });
    await RssNotificationManager.showNewArticlesNotification(1);
    expect(deliveries, 0);
    granted = true;
    await RssNotificationManager.showNewArticlesNotification(1);
    expect(deliveries, 1);
  });

  testWidgets('保存通知退出失败时不改变偏好或显示状态', (tester) async {
    final previous = SharedPreferencesStorePlatform.instance;
    SharedPreferencesStorePlatform.instance = _RejectingNotificationStore();
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'checkPermissions') return {'isEnabled': false};
      fail('Unexpected notification call: ${call.method}');
    });
    await tester.pumpWidget(
      const MaterialApp(home: RssAutoRefreshSettingsPage()),
    );
    await tester.pumpAndSettle();
    final reminder = find.widgetWithText(SwitchListTile, '新文章通知');
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(reminder).value, isTrue);
    expect(find.text('操作失败，请稍后重试'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(notificationKey), isTrue);
  }, variant: ios);

  test('通知初始化不弹窗，已有授权和并发请求均不重复申请', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var granted = true;
    var requests = 0;
    final response = Completer<bool>();
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'initialize') {
        final settings = call.arguments as Map;
        expect(settings['requestAlertPermission'], isFalse);
        expect(settings['requestBadgePermission'], isFalse);
        expect(settings['requestSoundPermission'], isFalse);
        return true;
      }
      if (call.method == 'checkPermissions') return {'isEnabled': granted};
      if (call.method == 'requestPermissions') {
        requests++;
        return response.future;
      }
      fail('Unexpected notification call: ${call.method}');
    });
    final service = NotificationService();
    await service.init();
    expect(await service.requestPermissions(), isTrue);
    expect(requests, 0);

    granted = false;
    final first = service.requestPermissions();
    final second = service.requestPermissions();
    response.complete(false);
    expect(await first, isFalse);
    expect(await second, isFalse);
    expect(requests, 1);
  });

  test('Android 只在需要时申请，并确认系统已允许通知', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    var enabled = false;
    var requests = 0;
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'areNotificationsEnabled') return enabled;
      if (call.method == 'requestNotificationsPermission') {
        requests++;
        return true;
      }
      fail('Unexpected notification call: ${call.method}');
    });
    final service = NotificationService();
    expect(await service.requestPermissions(), isFalse);
    expect(requests, 1);

    enabled = true;
    expect(await service.requestPermissions(), isTrue);
    expect(requests, 1);
  });
}

class _RejectingNotificationStore extends InMemorySharedPreferencesStore {
  _RejectingNotificationStore()
    : super.withData({
        'flutter.rss_auto_refresh_enabled': true,
        'flutter.rss_notification_enabled': true,
      });

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}
