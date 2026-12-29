import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/proxy_storage_service.dart';
import 'package:legado_ios/pages/settings/proxy_settings_page.dart';
import 'package:legado_ios/providers/proxy_provider.dart' as network;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _ReadOnly extends InMemorySharedPreferencesStore {
  _ReadOnly() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<network.ProxyProvider> open(WidgetTester tester) async {
    final provider = network.ProxyProvider();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: const MaterialApp(home: ProxySettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加代理').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(CupertinoTextField).first, '127.0.0.1');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    return provider;
  }

  testWidgets('新代理保存后展示未检查状态，停用后不计入健康统计', (tester) async {
    final provider = await open(tester);
    expect(provider.proxies.single.host, '127.0.0.1');
    expect(find.textContaining('未检查'), findsWidgets);
    expect(provider.statistics['unchecked'], 1);
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    expect((await ProxyStorageService.loadProxies()).single.enabled, false);
    expect(provider.statistics['healthy'], 0);
    expect(provider.statistics['unhealthy'], 0);
    expect(provider.statistics['unchecked'], 0);
  });

  testWidgets('代理写入失败保留编辑内容，不误报成功', (tester) async {
    SharedPreferencesStorePlatform.instance = _ReadOnly();
    final provider = await open(tester);
    expect(provider.proxies, isEmpty);
    expect(await ProxyStorageService.loadProxies(), isEmpty);
    expect(find.textContaining('代理配置未保存'), findsWidgets);
    expect(find.text('127.0.0.1'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });
}
