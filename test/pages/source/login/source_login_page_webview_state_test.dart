import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/login/source_login_page.dart';

void main() {
  testWidgets('verification opens the challenge URL with the source name', (
    tester,
  ) async {
    const challengeUrl = 'https://site.example/search?q=test';
    final source = BookSource(
      bookSourceUrl: 'https://site.example',
      bookSourceName: '验证书源',
      loginUrl: 'https://site.example/login',
      loginUi: '[{"name":"自定义登录","type":"button","action":"Login()"}]',
    );
    Uri? openedUri;

    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginPage(
          loginUrl: challengeUrl,
          source: source,
          forceWebView: true,
          webViewBuilderOverride:
              ({
                required initialUri,
                required onPageStarted,
                required onPageFinished,
                required onWebResourceError,
              }) {
                openedUri = initialUri;
                return const SizedBox.expand();
              },
        ),
      ),
    );

    expect(openedUri, Uri.parse(challengeUrl));
    expect(find.textContaining(source.bookSourceName), findsOneWidget);
    expect(find.text('自定义登录'), findsNothing);
  });

  testWidgets('WebView加载失败显示错误而不是空白', (tester) async {
    late SourceLoginWebResourceErrorCallback webResourceErrorCallback;
    late ValueChanged<String> pageFinishedCallback;
    var buildCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginPage(
          loginUrl: 'https://login.example/sign-in',
          webViewBuilderOverride:
              ({
                required initialUri,
                required onPageStarted,
                required onPageFinished,
                required onWebResourceError,
              }) {
                buildCount++;
                webResourceErrorCallback = onWebResourceError;
                pageFinishedCallback = onPageFinished;
                return const ColoredBox(
                  key: ValueKey<String>('fake-login-webview'),
                  color: Colors.white,
                  child: SizedBox.expand(),
                );
              },
        ),
      ),
    );
    await tester.pump();

    webResourceErrorCallback(
      'The Internet connection appears to be offline.',
      isForMainFrame: true,
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('网页加载失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('返回'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pump();

    expect(buildCount, 2);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('网页加载失败'), findsNothing);

    pageFinishedCallback('https://login.example/sign-in');
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('fake-login-webview')),
      findsOneWidget,
    );
  });

  testWidgets('WebView子资源加载失败不替换登录页面', (tester) async {
    late SourceLoginWebResourceErrorCallback webResourceErrorCallback;
    late ValueChanged<String> pageFinishedCallback;

    await tester.pumpWidget(
      MaterialApp(
        home: SourceLoginPage(
          loginUrl: 'https://login.example/sign-in',
          webViewBuilderOverride:
              ({
                required initialUri,
                required onPageStarted,
                required onPageFinished,
                required onWebResourceError,
              }) {
                webResourceErrorCallback = onWebResourceError;
                pageFinishedCallback = onPageFinished;
                return const SizedBox(
                  key: ValueKey<String>('fake-login-webview'),
                  child: ColoredBox(color: Colors.white),
                );
              },
        ),
      ),
    );
    await tester.pump();

    pageFinishedCallback('https://login.example/sign-in');
    await tester.pump();
    webResourceErrorCallback('Failed to load an image.', isForMainFrame: false);
    await tester.pump();

    expect(find.textContaining('网页加载失败'), findsNothing);
    expect(find.text('重试'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('fake-login-webview')),
      findsOneWidget,
    );
  });
}
