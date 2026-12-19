import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/services/cache/preload_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('预加载配置使用标准 JSON 保存格式并可完整恢复', () {
    const config = PreloadConfig(
      enabled: false,
      chapterCount: 9,
      imageCount: 18,
      strategy: PreloadStrategy.aggressive,
      wifiOnly: true,
      pauseOnLowBattery: false,
      lowBatteryThreshold: 35,
      memoryLimitMB: 256,
      preloadImages: false,
      maxConcurrentDownloads: 4,
      enableIdlePreload: false,
      idleDelaySeconds: 12,
    );

    final encoded = PreloadManager.encodeConfigForStorage(config);

    expect(encoded, contains('"chapterCount":9'));
    expect(encoded, contains('"strategy":"aggressive"'));
    expect(encoded, isNot(contains('PreloadStrategy.')));

    expect(PreloadManager.decodeConfigFromStorage(encoded), config);
  });

  test('历史 Dart Map 字符串不会被误解析为有效配置', () {
    expect(
      () => PreloadManager.decodeConfigFromStorage(
        '{enabled: false, chapterCount: 9, strategy: aggressive}',
      ),
      throwsFormatException,
    );
  });
}
