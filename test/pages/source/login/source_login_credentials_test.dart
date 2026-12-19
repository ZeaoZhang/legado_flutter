import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/pages/source/login/source_login_page.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';

void main() {
  for (final value in ['new', 'old']) {
    testWidgets('保存原生凭证 $value，不使用缓存覆盖或要求变化', (tester) async {
      const sourceUrl = 'https://source.credentials.test/';
      final attempt = JsBridge.beginLoginAttempt(sourceUrl);
      await tester.runAsync(() async {
        final manager = CookieManager();
        await manager.initialize();
        await manager.replaceCookie(
          'https://login.credentials.test/account',
          'sid=old',
        );
      });
      SourceLoginResult? result;
      final reads = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<SourceLoginResult>(
                    MaterialPageRoute(
                      builder: (_) => SourceLoginPage(
                        loginUrl: 'https://login.credentials.test/account',
                        attempt: attempt,
                        cookieReaderOverride: (url) async {
                          reads.add(url);
                          return [
                            CookieData(
                              name: 'sid',
                              value: value,
                              domain: 'login.credentials.test',
                              path: '/account',
                              httpOnly: true,
                              secure: true,
                            ),
                          ];
                        },
                        webViewBuilderOverride:
                            ({
                              required initialUri,
                              required onPageStarted,
                              required onPageFinished,
                              required onWebResourceError,
                            }) => const SizedBox.expand(),
                      ),
                    ),
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('保存登录信息'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.attempt, attempt);
      await JsBridge.runSourceCacheWriteBarrier(sourceUrl, () async {});
      expect(await SourceLoginFlowHelper.persistLoginResult(result!), isFalse);
      expect(
        result!.cookieForUrl('https://login.credentials.test/account/book'),
        'sid=$value',
      );
      expect(result!.cookieForUrl('https://login.credentials.test/'), isNull);
      expect(
        result!.cookieForUrl('http://login.credentials.test/account'),
        isNull,
      );
      expect(result!.cookieDataByUrl.values.single.single.httpOnly, isTrue);
      expect(reads, ['https://login.credentials.test/account']);
    });
  }

  testWidgets('没有凭证时保留页面并提示，不能报告成功', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginPage(
          loginUrl: 'https://empty.credentials.test/login',
          cookieReaderOverride: (_) async => [],
          webViewBuilderOverride:
              ({
                required initialUri,
                required onPageStarted,
                required onPageFinished,
                required onWebResourceError,
              }) => const SizedBox.expand(),
        ),
      ),
    );
    await tester.tap(find.text('保存登录信息'));
    await tester.pump();
    expect(find.text('没有读取到 Cookie 或登录请求头。请完成登录后重试。'), findsOneWidget);
    expect(find.byType(SourceLoginPage), findsOneWidget);
  });
}
