import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/providers/proxy_provider.dart' as proxy_provider;
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('通用、网络、存储和隐私设置保存后可重新读取', () async {
    final prefs = await SharedPreferences.getInstance();
    final service = SettingsService(prefs);
    final provider = SettingsProvider(settingsService: service);
    await provider.initialize();

    expect(
      await provider.updateGeneral(
        (latest) => latest.copyWith(
          showUnread: false,
          bookshelfLayout: 1,
          threadCount: 8,
          autoUpdateSubscription: false,
        ),
      ),
      isTrue,
    );
    expect(
      await provider.updateNetwork(
        (latest) => latest.copyWith(
          userAgent: 'LegadoReleaseTest/1.0',
          forceWebView: true,
        ),
      ),
      isTrue,
    );
    expect(
      await provider.updateCache(
        (latest) => latest.copyWith(bitmapCacheSize: 128, imageRetainNum: 42),
      ),
      isTrue,
    );
    expect(
      await provider.updatePrivacy(
        (latest) => latest.copyWith(recordLog: true, recordHeapDump: true),
      ),
      isTrue,
    );

    final reloaded = await service.loadConfig();
    expect(reloaded.general.showUnread, isFalse);
    expect(reloaded.general.bookshelfLayout, 1);
    expect(reloaded.general.threadCount, 8);
    expect(reloaded.general.autoUpdateSubscription, isFalse);
    expect(reloaded.network.userAgent, 'LegadoReleaseTest/1.0');
    expect(reloaded.network.forceWebView, isTrue);
    expect(reloaded.cache.bitmapCacheSize, 128);
    expect(reloaded.cache.imageRetainNum, 42);
    expect(reloaded.privacy.recordLog, isTrue);
    expect(reloaded.privacy.recordHeapDump, isTrue);
  });

  test('代理配置新增、编辑、删除会持久化到 Provider 状态', () async {
    final provider = proxy_provider.ProxyProvider();
    await provider.initialize();

    final config = ProxyConfig(
      id: 'release-proxy',
      host: '127.0.0.1',
      port: 8080,
      type: ProxyType.http,
      description: 'release test',
    );

    expect(await provider.addProxy(config), isTrue);
    expect(provider.proxies, contains(config));

    final edited = config.copyWith(port: 18080, enabled: false);
    expect(await provider.updateProxy(edited), isTrue);
    expect(provider.proxies.single.port, 18080);
    expect(provider.proxies.single.enabled, isFalse);

    expect(await provider.removeProxy(config.id), isTrue);
    expect(provider.proxies, isEmpty);

    provider.dispose();
  });
}
