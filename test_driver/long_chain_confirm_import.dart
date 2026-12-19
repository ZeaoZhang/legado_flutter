import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

void main() {
  late FlutterDriver driver;

  setUpAll(() async {
    driver = await FlutterDriver.connect();
  });

  tearDownAll(() async {
    await driver.close();
  });

  test('import the selected book sources from inline review', () async {
    final importSelected = find.byValueKey('book-source-preview-import-selected');
    await driver.waitFor(importSelected, timeout: const Duration(seconds: 30));
    await driver.tap(importSelected);
    await driver.waitUntilNoTransientCallbacks(
      timeout: const Duration(seconds: 60),
    );
  });
}
