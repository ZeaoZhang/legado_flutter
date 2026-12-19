import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

Future<void> _tapFirstAvailable(
  FlutterDriver driver,
  List<SerializableFinder> finders, {
  Duration timeout = const Duration(seconds: 15),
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
    'search detail and reader next chapter flow',
    () async {
      await driver.waitFor(find.text('找到 1 本书'));
      await driver.waitFor(find.text('佚名'));
      await driver.tap(find.text('佚名'));

      await _tapFirstAvailable(driver, [
        find.text('开始阅读'),
        find.text('继续阅读'),
      ], timeout: const Duration(seconds: 45));

      await driver.waitFor(
        find.byValueKey(0),
        timeout: const Duration(seconds: 60),
      );
      await driver.tap(find.byValueKey(0));
      await _tapFirstAvailable(driver, [
        find.text('下一章'),
        find.text('目录'),
      ], timeout: const Duration(seconds: 20));
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 30),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
