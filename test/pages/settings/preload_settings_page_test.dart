import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/preload_settings_page.dart';
import 'package:legado_ios/providers/preload_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/cache/preload_manager.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _UnusedCache extends Fake implements ChapterCacheService {}

class _ReadOnlyStore extends InMemorySharedPreferencesStore {
  _ReadOnlyStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  Future<PreloadManager> open(WidgetTester tester) async {
    final manager = PreloadManager(
      chapterRepository: ChapterRepository(),
      bookSourceRepository: BookSourceRepository(),
      chapterCacheService: _UnusedCache(),
      battery: Battery(),
      connectivity: Connectivity(),
    );
    addTearDown(manager.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PreloadProvider(preloadManager: manager),
        child: const MaterialApp(home: PreloadSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    return manager;
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('预加载设置同步到阅读服务，重新打开后仍生效', (tester) async {
    final manager = await open(tester);
    await tester.tap(find.text('仅在 Wi-Fi 下预加载'));
    await tester.pumpAndSettle();
    expect(manager.preloadService.config.wifiOnly, isTrue);
    await tester.tap(find.text('启用预加载'));
    await tester.pumpAndSettle();
    expect(find.text('预加载章节数'), findsNothing);
    expect(manager.preloadService.config.enabled, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = await open(tester);
    expect(reopened.preloadService.config.enabled, isFalse);
    expect(reopened.preloadService.config.wifiOnly, isTrue);
    expect(find.text('预加载章节数'), findsNothing);
  });

  testWidgets('保存失败保留已生效的预加载配置并提示', (tester) async {
    SharedPreferencesStorePlatform.instance = _ReadOnlyStore();
    final manager = await open(tester);
    await tester.tap(find.text('启用预加载'));
    await tester.pumpAndSettle();
    expect(manager.preloadService.config.enabled, isTrue);
    expect((await PreloadManager.readStoredConfig()).enabled, isTrue);
    expect(find.text('预加载章节数'), findsOneWidget);
    expect(find.textContaining('预加载设置未保存'), findsOneWidget);
  });
}
