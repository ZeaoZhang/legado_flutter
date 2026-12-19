import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/main.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/services/app_lifecycle_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAppLifecycleService extends AppLifecycleService {
  final StreamController<AppLifecycleState> _controller =
      StreamController<AppLifecycleState>.broadcast();

  @override
  Stream<AppLifecycleState> get lifecycleStream => _controller.stream;

  @override
  void initialize() {}

  void emit(AppLifecycleState state) => _controller.add(state);

  @override
  void dispose() => _controller.close();
}

Future<void> pumpGate(WidgetTester tester, AppProvider provider) {
  return tester.pumpWidget(
    ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: Consumer<AppProvider>(
        builder: (context, appProvider, child) {
          return AppStartupStateGate(
            appProvider: appProvider,
            bypassInitializationScreen: false,
            child: const Directionality(
              textDirection: TextDirection.ltr,
              child: Text('app content'),
            ),
          );
        },
      ),
    ),
  );
}

class _ThrowingLifecycleService extends AppLifecycleService {
  final StreamController<AppLifecycleState> _controller =
      StreamController<AppLifecycleState>.broadcast();

  @override
  Stream<AppLifecycleState> get lifecycleStream => _controller.stream;

  @override
  void initialize() {
    throw StateError('boom during startup');
  }

  @override
  void dispose() {
    _controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'iPad 缩窗时返回键避开系统窗口控制区，全屏恢复原安全区',
    (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.display.size = const Size(1640, 2360);
      tester.view.physicalSize = const Size(810, 2120);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.display.resetSize);
      addTearDown(tester.view.resetPhysicalSize);
      final provider = AppProvider(
        lifecycleService: _FakeAppLifecycleService(),
      );
      addTearDown(provider.dispose);
      await tester.pumpWidget(
        AppStartupStateGate(
          appProvider: provider,
          bypassInitializationScreen: true,
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: SafeArea(
              child: Align(alignment: Alignment.topLeft, child: Text('返回')),
            ),
          ),
        ),
      );
      final back = find.text('返回');
      final original = tester.element(back);
      expect(tester.getTopLeft(back).dy, greaterThanOrEqualTo(76));
      tester.view.physicalSize = const Size(1640, 2360);
      await tester.pump();
      expect(tester.getTopLeft(back).dy, 0);
      expect(tester.element(back), same(original));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );
  testWidgets('shows initialization screen before startup completes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final provider = AppProvider(lifecycleService: _FakeAppLifecycleService());
    addTearDown(provider.dispose);

    await pumpGate(tester, provider);

    expect(find.text('Initializing...'), findsOneWidget);
    expect(find.text('app content'), findsNothing);
  });

  testWidgets('初始化失败时显示错误页而不是无限 Initializing', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final provider = AppProvider(lifecycleService: _ThrowingLifecycleService());
    addTearDown(provider.dispose);

    await provider.initialize();
    expect(provider.isInitialized, isFalse);

    await tester.pumpWidget(
      AppStartupStateGate(
        appProvider: provider,
        bypassInitializationScreen: false,
        child: const Text('app content'),
      ),
    );

    expect(find.text('初始化失败'), findsOneWidget);
    expect(find.textContaining('boom during startup'), findsOneWidget);
    expect(find.text('Initializing...'), findsNothing);
    expect(find.text('app content'), findsNothing);
  });

  testWidgets('initialized app keeps content mounted while switching apps', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final lifecycleService = _FakeAppLifecycleService();
    final provider = AppProvider(lifecycleService: lifecycleService);
    addTearDown(provider.dispose);

    await provider.initialize();
    await pumpGate(tester, provider);
    expect(find.text('app content'), findsOneWidget);
    expect(find.text('Initializing...'), findsNothing);

    for (final state in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.paused,
      AppLifecycleState.resumed,
    ]) {
      lifecycleService.emit(state);
      await tester.pump();

      expect(
        find.text('app content'),
        findsOneWidget,
        reason: 'content must remain visible in $state',
      );
      expect(
        find.text('Initializing...'),
        findsNothing,
        reason: 'startup screen must not return in $state',
      );
    }
  });
}
