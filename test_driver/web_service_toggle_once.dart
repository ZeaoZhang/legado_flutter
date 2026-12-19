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

  test('toggle web service switch once', () async {
    final toggle = find.byValueKey('web-service-enabled-switch');
    await driver.waitFor(toggle);
    await driver.tap(toggle);
  });
}
