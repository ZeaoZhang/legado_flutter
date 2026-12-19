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
    } catch (error) {
      lastError = error;
      if (!error.toString().contains('No root widget is attached')) {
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
    'RSS playback template renders as inline WebView page',
    () async {
      await waitForAfterRootAttached(
        driver,
        find.byValueKey('rss-reader-webview-ready'),
        timeout: const Duration(seconds: 60),
      );
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 60),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
