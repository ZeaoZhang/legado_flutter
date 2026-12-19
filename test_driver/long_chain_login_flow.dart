import 'package:flutter_driver/flutter_driver.dart';
import 'package:test/test.dart';

void main() {
  const expectedSourceName = String.fromEnvironment(
    'LEGADO_E2E_EXPECT_LOGIN_SOURCE_NAME',
    defaultValue: '笔趣阁',
  );

  late FlutterDriver driver;

  setUpAll(() async {
    driver = await FlutterDriver.connect();
  });

  tearDownAll(() async {
    await driver.close();
  });

  test(
    'source login page can be opened and completed in e2e mode',
    () async {
      await driver.waitFor(
        find.text('登录 - $expectedSourceName'),
        timeout: const Duration(seconds: 45),
      );
      await driver.waitFor(
        find.text('E2E 完成登录'),
        timeout: const Duration(seconds: 45),
      );
      await driver.tap(find.text('E2E 完成登录'));
      await driver.waitUntilNoTransientCallbacks(
        timeout: const Duration(seconds: 30),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
