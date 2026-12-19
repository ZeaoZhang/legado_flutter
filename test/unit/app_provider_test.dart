import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/app_state.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/services/app_lifecycle_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAppLifecycleService extends AppLifecycleService {
  final StreamController<AppLifecycleState> _controller =
      StreamController<AppLifecycleState>.broadcast();

  bool initializeCalled = false;
  bool disposeCalled = false;

  @override
  Stream<AppLifecycleState> get lifecycleStream => _controller.stream;

  @override
  void initialize() {
    initializeCalled = true;
  }

  void emit(AppLifecycleState state) {
    _controller.add(state);
  }

  @override
  void dispose() {
    disposeCalled = true;
    _controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeAppLifecycleService lifecycleService;
  late AppProvider provider;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    lifecycleService = _FakeAppLifecycleService();
    provider = AppProvider(lifecycleService: lifecycleService);
  });

  tearDown(() {
    provider.dispose();
  });

  test('initialize registers lifecycle observer service', () async {
    await provider.initialize();

    expect(lifecycleService.initializeCalled, isTrue);
    expect(provider.appState, AppState.running);
  });

  test('lifecycle events update app state after initialization', () async {
    await provider.initialize();

    lifecycleService.emit(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(provider.appState, AppState.background);

    lifecycleService.emit(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(provider.appState, AppState.running);
  });

  test(
    'successful startup remains initialized across lifecycle states',
    () async {
      await provider.initialize();
      expect(provider.isInitialized, isTrue);

      lifecycleService.emit(AppLifecycleState.inactive);
      await Future<void>.delayed(Duration.zero);
      expect(provider.appState, AppState.inactive);
      expect(provider.isInitialized, isTrue);

      lifecycleService.emit(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(provider.appState, AppState.background);
      expect(provider.isInitialized, isTrue);

      lifecycleService.emit(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(provider.appState, AppState.running);
      expect(provider.isInitialized, isTrue);
    },
  );

  test(
    'release lifecycle keeps settings after background and foreground',
    () async {
      await provider.initialize();
      await provider.setThemeMode(ThemeMode.dark);
      await provider.setLocale(const Locale('zh', 'CN'));

      lifecycleService.emit(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);

      expect(provider.appState, AppState.background);
      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.locale, const Locale('zh', 'CN'));

      final prefsAfterPause = await SharedPreferences.getInstance();
      expect(prefsAfterPause.getInt('app_theme_mode'), ThemeMode.dark.index);
      expect(prefsAfterPause.getString('app_locale'), 'zh_CN');
      expect(prefsAfterPause.getBool('app_is_first_launch'), isFalse);
      expect(prefsAfterPause.getInt('app_last_launch_time'), isNotNull);

      lifecycleService.emit(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);

      expect(provider.appState, AppState.running);
      expect(provider.themeMode, ThemeMode.dark);
      expect(provider.locale, const Locale('zh', 'CN'));

      final reloadedLifecycle = _FakeAppLifecycleService();
      final reloadedProvider = AppProvider(lifecycleService: reloadedLifecycle);
      addTearDown(reloadedProvider.dispose);

      await reloadedProvider.initialize();

      expect(reloadedProvider.appState, AppState.running);
      expect(reloadedProvider.themeMode, ThemeMode.dark);
      expect(reloadedProvider.locale, const Locale('zh', 'CN'));
      expect(reloadedProvider.isFirstLaunch, isFalse);
    },
  );
}
