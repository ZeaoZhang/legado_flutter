import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

Future<void> waitForAfterRootAttached(
  FlutterDriver driver,
  SerializableFinder finder, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final deadline = DateTime.now().add(timeout);
  Object? lastError;

  while (DateTime.now().isBefore(deadline)) {
    try {
      await driver.waitFor(finder, timeout: const Duration(seconds: 5));
      return;
    } catch (e) {
      lastError = e;
      if (!e.toString().contains('No root widget is attached')) {
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  throw StateError('Timed out waiting for root widget: $lastError');
}

void main() {
  late FlutterDriver driver;

  setUpAll(() async {
    driver = await FlutterDriver.connect();
  });

  tearDownAll(() async {
    await driver.close();
  });

  test(
    'RSS description video renders player entry and opens native player',
    () async {
      await waitForAfterRootAttached(
        driver,
        find.text('RSS 视频实机测试'),
        timeout: const Duration(seconds: 60),
      );
      await waitForAfterRootAttached(
        driver,
        find.text('检测到 1 个媒体项'),
        timeout: const Duration(seconds: 60),
      );
      await waitForAfterRootAttached(
        driver,
        find.text('原生播放'),
        timeout: const Duration(seconds: 60),
      );

      await driver.tap(find.text('原生播放'));
      await waitForAfterRootAttached(
        driver,
        find.text('RSS 视频实机样例'),
        timeout: const Duration(seconds: 60),
      );
      await waitForAfterRootAttached(
        driver,
        find.byValueKey('rss-native-video-player-ready'),
        timeout: const Duration(seconds: 60),
      );
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 60),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
