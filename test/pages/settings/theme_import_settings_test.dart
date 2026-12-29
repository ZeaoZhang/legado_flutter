import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/theme_download_api.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/settings/theme/theme_editor_page.dart';
import 'package:legado_ios/pages/settings/theme_settings_screen.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/backup/transfer_preferences.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _Loopback extends HttpOverrides {}

class _RejectImport extends InMemorySharedPreferencesStore {
  _RejectImport() : super.empty();
  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      key.endsWith('custom_themes')
      ? false
      : super.setValue(valueType, key, value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final base = ThemePresets.defaultLight;
  final theme = base.copyWith(
    id: 'local-paper',
    name: '试读主题',
    isPreset: false,
    alternateColors: ThemePresets.defaultDark.colors.copyWith(
      cardBackground: const Color(0xff121212),
    ),
    effects: base.effects.copyWith(
      backgroundImage: '/device/private/paper.jpg',
    ),
  );
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('关闭操作菜单后才读到剪贴板的主题也可预览，取消全选不导入', (tester) async {
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.initialize();
    final settings = SettingsProvider(
      settingsService: SettingsService(await SharedPreferences.getInstance()),
    );
    addTearDown(settings.dispose);
    final result = Completer<Map<String, String>>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData' ? result.future : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: const MaterialApp(home: ThemeSettingsScreen()),
      ),
    );
    await tester.ensureVisible(find.text('导入主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从剪贴板导入'));
    await tester.pumpAndSettle();
    result.complete({'text': jsonEncode(theme.toJson())});
    await tester.pumpAndSettle();
    expect(find.text('试读主题'), findsOneWidget);
    await tester.tap(find.text('取消全选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(provider.customThemes, isEmpty);
    expect(find.text('全选'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(provider.customThemes.single.name, '试读主题');
    expect(provider.customThemes.single.effects.backgroundImage, isNull);
  });

  test('导入导出与迁移保留第二套颜色，排除原设备的图片路径，同名主题不会覆盖', () async {
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.initialize();
    final single = provider.exportThemeToJson(theme);
    expect(single, isNot(contains('/device/')));
    expect(await provider.importThemesFromJson(single), 1);
    expect(await provider.importThemesFromJson(single), 1);
    await provider.reloadSettings();
    expect(provider.customThemes.map((item) => item.id).toSet().length, 2);
    expect(provider.customThemes.map((item) => item.name).toSet().length, 2);
    await provider.applyTheme(provider.customThemes.first);
    final payload = await TransferPreferences.capture();
    SharedPreferences.setMockInitialValues({});
    await TransferPreferences.parse(payload).restoreWith(() async {});
    await provider.reloadSettings();
    expect(provider.darkThemeData.cardTheme.color, const Color(0xff121212));
    expect(provider.currentTheme?.name, '试读主题');
  });

  for (final changeBrightness in [false, true]) {
    testWidgets('编辑自定义主题${changeBrightness ? '亮暗模式' : '名称'}后重启保留两套配色和其余设置', (
      tester,
    ) async {
      final provider = ThemeProvider();
      addTearDown(provider.dispose);
      await provider.initialize();
      final original = theme.copyWith(
        author: '主题作者',
        version: '2.7',
        colors: theme.colors.copyWith(
          primaryVariant: const Color(0xff001234),
          cardBackground: const Color(0xffdcdbd5),
        ),
        typography: theme.typography.copyWith(
          fontFamily: 'Custom Font',
          letterSpacing: 0.2,
        ),
        spacing: theme.spacing.copyWith(buttonElevation: 4),
        effects: theme.effects.copyWith(backgroundOpacity: 0.6),
      );
      await provider.addCustomTheme(original);
      await provider.applyTheme(original);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: provider,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => ThemeEditorPage(themeToEdit: original),
                    ),
                  ),
                  child: const Text('打开编辑器'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开编辑器'));
      await tester.pumpAndSettle();
      if (changeBrightness) {
        await tester.tap(find.text('深色主题'));
      } else {
        await tester.enterText(find.byType(TextField).first, '修改后的主题');
      }
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('主题已更新'), findsOneWidget);
      expect(
        provider.themeMode,
        changeBrightness ? ThemeMode.dark : ThemeMode.light,
      );

      final reopened = ThemeProvider();
      addTearDown(reopened.dispose);
      await reopened.initialize();
      final saved = reopened.customThemes.single;
      expect(saved.name, changeBrightness ? original.name : '修改后的主题');
      expect(saved.isDark, changeBrightness);
      expect(saved.author, '主题作者');
      expect(saved.version, '2.7');
      expect(saved.typography.toJson(), original.typography.toJson());
      expect(saved.spacing.toJson(), original.spacing.toJson());
      expect(saved.effects.toJson(), original.effects.toJson());
      expect(reopened.currentTheme?.id, original.id);
      expect(
        reopened.themeForBrightness(false).colors.toJson(),
        original.colors.toJson(),
      );
      expect(
        reopened.themeForBrightness(true).colors.toJson(),
        original.alternateColors!.toJson(),
      );
    });
  }

  test('远程主题下载后可预览和导入，两个入口都移除本地图片路径', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(theme.toJson()));
      await request.response.close();
    });

    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.initialize();
    final text = await HttpOverrides.runWithHttpOverrides(
      () => ThemeDownloadApi.download(
        '  http://${server.address.address}:${server.port}/theme.json  ',
      ),
      _Loopback(),
    );
    final preview = provider.parseThemes(text).single;
    expect(preview.name, '试读主题');
    expect(preview.effects.backgroundImage, isNull);
    expect(await provider.importThemes([preview, theme]), 2);

    await provider.reloadSettings();
    expect(provider.customThemes.map((item) => item.name), [
      '试读主题',
      '试读主题 (2)',
    ]);
    for (final item in provider.customThemes) {
      expect(item.effects.backgroundImage, isNull);
      expect(item.alternateColors?.cardBackground, const Color(0xff121212));
    }
  });

  test('无效或写入失败的主题批次不能留下半个导入结果', () async {
    final provider = ThemeProvider();
    addTearDown(provider.dispose);
    await provider.initialize();
    await expectLater(
      provider.importThemesFromJson(
        jsonEncode([theme.toJson(), theme.copyWith(name: '').toJson()]),
      ),
      throwsFormatException,
    );
    expect(provider.customThemes, isEmpty);
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesStorePlatform.instance = _RejectImport();
    await expectLater(
      provider.importThemesFromJson(jsonEncode([theme.toJson()])),
      throwsStateError,
    );
    expect(provider.customThemes, isEmpty);
  });
}
