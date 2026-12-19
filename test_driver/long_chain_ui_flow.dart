import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

Future<void> _tapFirstAvailable(
  FlutterDriver driver,
  List<SerializableFinder> finders, {
  Duration timeout = const Duration(seconds: 12),
}) async {
  Object? lastError;
  for (final finder in finders) {
    try {
      await driver.waitFor(finder, timeout: timeout);
      await driver.tap(finder);
      return;
    } catch (error) {
      lastError = error;
    }
  }
  throw StateError('No tappable finder found: $lastError');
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
    'search detail bookshelf source and reader flow',
    () async {
      await driver.waitFor(find.text('找到 1 本书'));
      await driver.waitFor(find.text('佚名'));
      await driver.tap(find.text('佚名'));

      await _tapFirstAvailable(driver, [find.text('加入书架'), find.text('移除书架')]);
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 30),
      );

      await driver.waitFor(
        find.text('换源'),
        timeout: const Duration(seconds: 30),
      );
      await driver.tap(find.text('换源'));
      await driver.waitFor(
        find.text('更换书源'),
        timeout: const Duration(seconds: 30),
      );
      await driver.tap(find.byValueKey('change-source-back'));

      await _tapFirstAvailable(driver, [find.text('开始阅读'), find.text('继续阅读')]);
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 45),
      );

      await driver.waitFor(
        find.byValueKey('reader-e2e-show-menu'),
        timeout: const Duration(seconds: 45),
      );
      await driver.tap(find.byValueKey('reader-e2e-show-menu'));
      await _tapFirstAvailable(driver, [
        find.text('下一章'),
        find.text('目录'),
      ], timeout: const Duration(seconds: 12));
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 30),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
